// Where Pi's tools keep their files on each platform: the family folders of
// each kind (`piFoldersOn`), and pi-env's own folders below them (`envPathsOn`,
// `remoteToolsDir`).
//
// Port of `packages/env/src/paths.ts` at the pinned upstream SHA. The daemon
// computes pi-env's the same way (`daemon/src/paths.rs`); upstream checks both
// against the shared fixture `docs/platform-paths.json`. Platforms use Node's
// names (`darwin`, `win32`, `linux`, `android`, ...), as `hello` reports them
// after `nodePlatform`.
library;

import 'package:path/path.dart' as p;

import 'connection.dart';

/// The family folder of Pi's tools for each kind of file, in the platform's
/// own spelling.
class PiFolders {
  /// The folders of each kind.
  const PiFolders({
    required this.config,
    required this.data,
    required this.state,
    required this.cache,
  });

  /// What a person writes and may share between machines.
  final String config;

  /// The machine's own data.
  final String data;

  /// Logs and other state worth keeping but not backing up.
  final String state;

  /// What can be made again.
  final String cache;
}

/// pi-env's folders, in the platform's own spelling.
class EnvPaths {
  /// The folders pi-env uses.
  const EnvPaths({
    required this.data,
    required this.state,
    required this.tools,
  });

  /// The enrollment, the credentials, the port forwards and the installed
  /// binary.
  final String data;

  /// The agent's log and the status it reports.
  final String state;

  /// The pi-env binaries a deployment over SSH puts there.
  final String tools;
}

/// The family folders on [platform] for the user whose home is [home], the
/// environment being [env].
///
/// Apple's folders on macOS, which reads no variable; `%APPDATA%` and
/// `%LOCALAPPDATA%` on Windows; the XDG base directories elsewhere. A variable
/// counts only when it is an absolute path; paths are joined with the
/// platform's separator, whatever the host's.
PiFolders piFoldersOn(String platform, Map<String, String> env, String home) {
  if (platform == 'darwin') {
    final library = p.posix.join(home, 'Library');
    return PiFolders(
      config: p.posix.join(home, '.config', 'pi'),
      data: p.posix.join(library, 'Application Support', 'Pi'),
      state: p.posix.join(library, 'Logs', 'Pi'),
      cache: p.posix.join(library, 'Caches', 'Pi'),
    );
  }
  if (platform == 'win32') {
    final roaming = _absoluteOr(
        p.windows, env['APPDATA'], p.windows.join(home, 'AppData', 'Roaming'));
    final local = p.windows.join(
        _absoluteOr(p.windows, env['LOCALAPPDATA'],
            p.windows.join(home, 'AppData', 'Local')),
        'Pi');
    return PiFolders(
      config: p.windows.join(roaming, 'Pi'),
      data: local,
      state: p.windows.join(local, 'Logs'),
      cache: p.windows.join(local, 'Cache'),
    );
  }
  String base(String? variable, String fallback) => p.posix
      .join(_absoluteOr(p.posix, variable, p.posix.join(home, fallback)), 'pi');
  return PiFolders(
    config: base(env['XDG_CONFIG_HOME'], '.config'),
    data: base(env['XDG_DATA_HOME'], '.local/share'),
    state: base(env['XDG_STATE_HOME'], '.local/state'),
    cache: base(env['XDG_CACHE_HOME'], '.cache'),
  );
}

/// pi-env's folders on [platform] ([piFoldersOn]): `Env` and `Tools` on macOS
/// and Windows, `env` and `tools` elsewhere.
///
/// On Linux and Android no `XDG_*` variable counts: pi-env's files are found
/// from every shell, service manager and `ssh` command, whose variables differ,
/// so they are where the defaults put them.
EnvPaths envPathsOn(String platform, Map<String, String> env, String home) {
  final folders = piFoldersOn(
      platform, platform == 'win32' ? env : <String, String>{}, home);
  final titled = platform == 'darwin' || platform == 'win32';
  final join = platform == 'win32' ? p.windows.join : p.posix.join;
  return EnvPaths(
    data: join(folders.data, titled ? 'Env' : 'env'),
    state: join(folders.state, titled ? 'Env' : 'env'),
    tools: join(folders.data, titled ? 'Tools' : 'tools'),
  );
}

/// The Tools folder on a remote system, where a deployment puts the daemon:
/// from its [home] and, on Windows, the [dataHome] (`LOCALAPPDATA`) its probe
/// reported.
String remoteToolsDir(
    {required String platform, required String home, String? dataHome}) {
  final node = nodePlatform(platform, '')['platform']!;
  final env = dataHome == null
      ? <String, String>{}
      : <String, String>{'LOCALAPPDATA': dataHome};
  return envPathsOn(node, env, home).tools;
}

/// [value] when it is an absolute path, else [fallback]: a trust boundary, the
/// environment (the spec ignores others).
String _absoluteOr(p.Context paths, String? value, String fallback) =>
    value != null && paths.isAbsolute(value) ? value : fallback;
