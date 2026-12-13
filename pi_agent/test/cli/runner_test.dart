@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:pi/cli.dart';
import 'package:test/test.dart';

/// A minimal OpenAI-compatible SSE server, so the runner's wiring can be
/// checked without any real network access.
class _FakeOpenAIServer {
  HttpServer? _server;
  Map<String, dynamic>? lastBody;

  Uri get url => Uri.parse('http://127.0.0.1:${_server!.port}/v1');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      lastBody = raw.isEmpty ? null : jsonDecode(raw) as Map<String, dynamic>;
      request.response.statusCode = 200;
      request.response.headers.set('content-type', 'text/event-stream');
      for (final frame in [
        jsonEncode({
          'id': 'cmpl-1',
          'choices': [
            {
              'delta': {'content': 'Hello'},
              'finish_reason': null,
            },
          ],
        }),
        jsonEncode({
          'id': 'cmpl-1',
          'choices': [
            {'delta': {}, 'finish_reason': 'stop'},
          ],
        }),
      ]) {
        request.response.write('data: $frame\n\n');
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
  }

  Future<void> stop() => _server!.close(force: true);
}

void main() {
  test('the request system prompt names the model the request goes to',
      () async {
    final server = _FakeOpenAIServer();
    await server.start();
    addTearDown(server.stop);

    final output = StringBuffer();
    final code = await runPidart(
      parsePidartArgs(['hello']),
      env: {
        'PI_MODEL': 'openai/gpt-test',
        'PI_BASE_URL': server.url.toString(),
        'PI_API_KEY': 'test-key',
        'PI_SYSTEM_PROMPT': 'You are Exact.',
      },
      stdinLines: const Stream.empty(),
      write: output.write,
      writeErr: output.write,
    );

    expect(code, 0, reason: output.toString());
    final messages = server.lastBody!['messages'] as List;
    final system = messages.firstWhere(
      (message) => (message as Map)['role'] == 'system',
    ) as Map;
    expect(
      system['content'],
      'You are Exact.\n\n'
      '<model>\n'
      'You are powered by the model gpt-test (provider: openai).\n'
      '</model>',
    );
  });
}
