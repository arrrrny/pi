// A program running in a pseudo-terminal of a pi-env daemon.
//
// Port of `packages/env/src/terminal.ts` at the pinned upstream SHA.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'connection.dart';

/// Input larger than this goes to the daemon in several writes.
const int _writeChunk = 1024 * 1024;

/// Keeps a terminal's program running on the machine when the connection
/// ends, for a later [attachTerminal].
class TerminalKeep {
  /// A keep for [scope], with an optional JSON [tag] that [listTerminals]
  /// reports.
  const TerminalKeep(this.scope, [this.tag]);

  /// Who sees the terminal: [listTerminals], [attachTerminal] and
  /// [closeTerminal] of the same scope.
  final String scope;

  /// Any JSON value, reported by [listTerminals].
  final Object? tag;
}

/// Options for [openTerminal].
class TerminalOptions {
  /// Options with the required [cwd], [cols], [rows] and [onData], and optional
  /// [argv], [env], [inheritEnv] and [keep].
  TerminalOptions({
    required this.cwd,
    required this.cols,
    required this.rows,
    required this.onData,
    this.argv,
    this.env,
    this.inheritEnv,
    this.keep,
  });

  /// Working directory of the program; it must exist.
  final String cwd;

  /// Program and arguments. Default: the user's shell as a login shell.
  final List<String>? argv;

  /// Added to the daemon's environment, or the whole environment with
  /// [inheritEnv] false. Set `TERM` here.
  final Map<String, String>? env;

  /// Whether to inherit the daemon's environment.
  final bool? inheritEnv;

  /// The terminal's width in cells.
  final int cols;

  /// The terminal's height in cells.
  final int rows;

  /// Keep the program running when the connection ends (Unix daemons with
  /// feature `keptPty`); the terminal's [RemoteTerminal.kept] is its id.
  final TerminalKeep? keep;

  /// The terminal's raw output, in order, with the offset of its first byte in
  /// the terminal's output since start.
  final void Function(Uint8List bytes, int offset) onData;
}

/// Where an attachment to a kept terminal starts.
class TerminalAttached {
  /// An attachment starting at [from], after [skipped] unkept bytes, with the
  /// output's [end] at attach time and the terminal's [cols] and [rows].
  const TerminalAttached({
    required this.from,
    required this.skipped,
    required this.end,
    required this.cols,
    required this.rows,
  });

  /// The offset of the first byte it delivers: the requested one, or the
  /// oldest kept if that is later.
  final int from;

  /// Bytes after the requested offset that are no longer kept.
  final int skipped;

  /// The output's end when it attached: output before this offset is replay,
  /// from this offset on it is live.
  final int end;

  /// The terminal's width in cells.
  final int cols;

  /// The terminal's height in cells.
  final int rows;
}

/// Options for [attachTerminal].
class AttachTerminalOptions {
  /// Options with the required [scope], [id] and [onData], and optional
  /// [from].
  AttachTerminalOptions({
    required this.scope,
    required this.id,
    required this.onData,
    this.from,
  });

  /// The scope the terminal was kept under.
  final String scope;

  /// The kept terminal's id ([RemoteTerminal.kept], [KeptTerminal.id]).
  final String id;

  /// Deliver output from this offset on (default 0: all that is kept).
  final int? from;

  /// Output from [from] on, as for [openTerminal].
  final void Function(Uint8List bytes, int offset) onData;
}

/// A kept terminal as [listTerminals] reports it.
class KeptTerminal {
  /// A kept terminal from the daemon's fields.
  KeptTerminal({
    required this.id,
    required this.pid,
    required this.tag,
    required this.cols,
    required this.rows,
    required this.startedAt,
    required this.end,
    required this.exitCode,
  });

  /// A kept terminal from the daemon's JSON object.
  factory KeptTerminal.fromJson(Map<String, dynamic> fields) => KeptTerminal(
        id: fields['id'] as String? ?? '',
        pid: _int(fields['pid']),
        tag: fields['tag'],
        cols: _int(fields['cols']),
        rows: _int(fields['rows']),
        startedAt: _int(fields['startedAt']),
        end: _int(fields['end']),
        exitCode: fields['exitCode'] == null ? null : _int(fields['exitCode']),
      );

  /// The terminal's id.
  final String id;

  /// The program's process id.
  final int pid;

  /// The `tag` it was opened with; `null` without one.
  final Object? tag;

  /// The terminal's width in cells.
  final int cols;

  /// The terminal's height in cells.
  final int rows;

  /// When it started, in milliseconds since the epoch.
  final int startedAt;

  /// The offset after its last output byte.
  final int end;

  /// The program's exit code; `null` while it runs.
  final int? exitCode;
}

/// The foreground job of a terminal: its process group id, and its leader's
/// name if the system tells.
class TerminalForeground {
  /// A foreground job with [pid] and optional [name].
  const TerminalForeground(this.pid, [this.name]);

  /// The foreground process group id.
  final int pid;

  /// The leader's process name, when known.
  final String? name;
}

/// Where a terminal's request runs, for its follow-up requests.
class _TerminalRequest {
  _TerminalRequest(this.connection, this.id, this.session, this.abort,
      [this.kept]);

  final Connection connection;
  final int id;
  final int session;
  final AbortSignal abort;

  /// The kept terminal's scope and id.
  final ({String scope, String id})? kept;
}

/// A program running in a pseudo-terminal of a pi-env daemon.
///
/// An unkept terminal ends when the program exits, [close] kills it, or the
/// connection is lost (the daemon then kills it). A kept terminal's program
/// keeps running when the attachment ends ([detach], a lost connection);
/// [close] kills it.
class RemoteTerminal {
  /// A terminal handle for a request, the program's [pid], its [exited]
  /// future and, for an attachment, where it [attached].
  RemoteTerminal._(this._request, this.pid, this.exited, [this.attached])
      : kept = _request.kept?.id;

  final _TerminalRequest _request;

  /// The program's process id.
  final int pid;

  /// A kept terminal's id.
  final String? kept;

  /// Where an attachment of [attachTerminal] started.
  final TerminalAttached? attached;

  /// The exit code, once the program ended and its output was delivered;
  /// completes with the daemon's error, code `aborted` after [detach] (and
  /// after [close] of an unkept terminal), `ECONNRESET` when a kept terminal's
  /// holder died before its program.
  final Future<int> exited;

  /// Send input; once the terminal has ended, input is dropped.
  void write(Object data) {
    final bytes = data is String
        ? Uint8List.fromList(utf8.encode(data))
        : data as Uint8List;
    for (var offset = 0; offset < bytes.length; offset += _writeChunk) {
      _send(
          'ptyWrite',
          <String, dynamic>{},
          Uint8List.sublistView(
              bytes,
              offset,
              offset + _writeChunk < bytes.length
                  ? offset + _writeChunk
                  : bytes.length));
    }
  }

  /// Change the size; the program receives `SIGWINCH`.
  void resize(int cols, int rows) =>
      _send('ptyResize', <String, dynamic>{'cols': cols, 'rows': rows});

  /// Kill the program and everything in its session.
  ///
  /// A kept terminal is closed for good ([closeTerminal]): [exited] then
  /// completes with the killed program's exit code once its output was
  /// delivered.
  void close() {
    final kept = _request.kept;
    if (kept == null) {
      _request.abort.abort();
    } else {
      unawaited(closeTerminal(_request.connection, kept.scope, kept.id)
          .catchError((Object _) {}));
    }
  }

  /// End this attachment; a kept terminal's program keeps running. An unkept
  /// terminal is killed, as by [close].
  void detach() => _request.abort.abort();

  /// The job in the terminal's foreground when it is not the program itself.
  Future<TerminalForeground?> foreground() async {
    final reply = await _request.connection.request(
        'ptyForeground',
        <String, dynamic>{'target': _request.id},
        RequestOptions(session: _request.session));
    final foreground = reply.json['foreground'];
    if (foreground == null) return null;
    final map = foreground as Map;
    final name = map['name'];
    return TerminalForeground(
      _int(map['pid']),
      name is String && name.isNotEmpty ? name : null,
    );
  }

  void _send(String op, Map<String, dynamic> json, [Uint8List? payload]) {
    _request.connection
        .request(op, <String, dynamic>{...json, 'target': _request.id},
            RequestOptions(payload: payload, session: _request.session))
        // A terminal that ended or a lost connection: `exited` reports it.
        .catchError((_) => Reply(<String, dynamic>{}, Uint8List(0), 0));
  }
}

/// Fails with `not_supported` when the daemon was released before kept
/// terminals or runs on Windows.
Future<void> _requireKept(Connection connection) async {
  final info = await connection.info();
  if (!info.features.contains('keptPty')) {
    throw RemoteError(<String, dynamic>{
      'code': 'not_supported',
      'message':
          'The pi-env daemon cannot keep terminals; update it (or it runs on Windows)',
    });
  }
}

/// Runs [op] (`pty` or `ptyAttach`) and completes with its terminal once
/// `started` or `attached` arrives.
///
/// Output offsets of unkept terminals are counted here; kept terminals' come
/// from the daemon.
Future<RemoteTerminal> _follow(
  Connection connection,
  String op,
  Map<String, dynamic> json,
  void Function(Uint8List bytes, int offset) onData,
  String? scope,
) {
  final abort = AbortSignal();
  final started = Completer<RemoteTerminal>();
  int? requestId;
  int? requestSession;
  var counted = 0;
  late final Future<int> exited;
  exited = connection
      .request(
        op,
        json,
        RequestOptions(
          signal: abort,
          onStart: (id, session) {
            requestId = id;
            requestSession = session;
          },
          onEvent: (event, payload) {
            if (event['kind'] == 'output') {
              final offset = event['offset'] is num
                  ? (event['offset'] as num).toInt()
                  : counted;
              counted = offset + payload.length;
              onData(payload, offset);
              return;
            }
            if ((event['kind'] != 'started' && event['kind'] != 'attached') ||
                requestId == null ||
                requestSession == null) {
              return;
            }
            final id =
                event['kept'] is String ? event['kept'] as String : json['id'];
            final request = _TerminalRequest(
                connection,
                requestId!,
                requestSession!,
                abort,
                scope != null && id is String ? (scope: scope, id: id) : null);
            final attached = event['kind'] == 'attached'
                ? TerminalAttached(
                    from: _int(event['from']),
                    skipped: _int(event['skipped']),
                    end: _int(event['end']),
                    cols: _int(event['cols']),
                    rows: _int(event['rows']),
                  )
                : null;
            if (!started.isCompleted) {
              started.complete(RemoteTerminal._(
                  request, _int(event['pid']), exited, attached));
            }
          },
        ),
      )
      .then((reply) => _int(reply.json['exitCode']));
  // Failing before it started rejects the open; afterwards, `exited`
  // carries it.
  exited.catchError((Object error, StackTrace st) {
    if (!started.isCompleted) started.completeError(error, st);
    return 0;
  });
  return started.future;
}

/// Start a program in a new pseudo-terminal of the daemon behind
/// [connection].
///
/// With [TerminalOptions.keep], it fails with `not_supported` when the daemon
/// cannot keep terminals.
Future<RemoteTerminal> openTerminal(
    Connection connection, TerminalOptions options) async {
  if (options.keep != null) await _requireKept(connection);
  final keep = options.keep;
  return _follow(
    connection,
    'pty',
    <String, dynamic>{
      'cwd': options.cwd,
      if (options.argv != null) 'argv': options.argv,
      if (options.env != null) 'env': options.env,
      if (options.inheritEnv != null) 'inheritEnv': options.inheritEnv,
      'cols': options.cols,
      'rows': options.rows,
      if (keep != null)
        'keep': <String, dynamic>{
          'scope': keep.scope,
          if (keep.tag != null) 'tag': keep.tag,
        },
    },
    options.onData,
    keep?.scope,
  );
}

/// Attach to a kept terminal: the kept output from [AttachTerminalOptions.from]
/// on, then live output, until the program ended and its output was delivered.
///
/// Fails with `ENOENT` for an unknown id, `not_supported` when the daemon
/// cannot keep terminals.
Future<RemoteTerminal> attachTerminal(
    Connection connection, AttachTerminalOptions options) async {
  await _requireKept(connection);
  return _follow(
    connection,
    'ptyAttach',
    <String, dynamic>{
      'scope': options.scope,
      'id': options.id,
      'from': options.from ?? 0,
    },
    options.onData,
    options.scope,
  );
}

/// The kept terminals of [scope], oldest first, ended ones included until they
/// are closed.
Future<List<KeptTerminal>> listTerminals(
    Connection connection, String scope) async {
  await _requireKept(connection);
  final reply =
      await connection.request('ptyList', <String, dynamic>{'scope': scope});
  final terminals = reply.json['terminals'];
  if (terminals is! List) return <KeptTerminal>[];
  return terminals
      .map((entry) =>
          KeptTerminal.fromJson(Map<String, dynamic>.from(entry as Map)))
      .toList();
}

/// Kill a kept terminal's program and everything in its session, and forget
/// its output; `ENOENT` for an unknown id.
Future<void> closeTerminal(
    Connection connection, String scope, String id) async {
  await _requireKept(connection);
  await connection
      .request('ptyClose', <String, dynamic>{'scope': scope, 'id': id});
}

int _int(Object? value) => value is num ? value.toInt() : int.parse('$value');
