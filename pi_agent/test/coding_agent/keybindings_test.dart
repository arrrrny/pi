// Loading `keybindings.json` with a parse-error warning and fallback to
// defaults.
//
// Port of the file-loading behavior of
// `packages/coding-agent/src/core/keybindings.ts` (`loadRawConfig`,
// `KeybindingsManager.create`, `KeybindingsManager.reload`,
// `KeybindingsManager.getLoadError`) at upstream
// `800bd82733d8ef7bbface0d9dc687b9bb857af19`. The behavioral change in this
// sync is #12818: invalid JSON in `keybindings.json` used to be dropped with no
// message; the manager now keeps a load error (file path + parse message) that
// interactive mode shows as a startup/`/reload` warning, and a top-level value
// that is not an object is reported as `expected a JSON object`.
//
// The test case is derived from `packages/coding-agent/test/keybindings.test.ts`
// ("KeybindingsManager file loading").

import 'dart:io';

import 'package:pi/coding_agent.dart';
import 'package:test/test.dart';

void main() {
  group('KeybindingsManager file loading', () {
    late Directory dir;
    late File path;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('pi-keybindings-');
      path = File('${dir.path}/keybindings.json');
    });

    tearDown(() {
      dir.deleteSync(recursive: true);
    });

    test('reports a parse error and falls back to defaults', () {
      path.writeAsStringSync('{"app.exit": ["ctrl+q"],}\n');
      final manager = KeybindingsManager.create(dir.path);

      expect(manager.getLoadError(),
          startsWith('Invalid keybindings file ${path.path}: '));
      expect(manager.getKeys('app.exit'), <String>['ctrl+d']);

      path.writeAsStringSync('{"app.exit": ["ctrl+q"]}\n');
      manager.reload();
      expect(manager.getLoadError(), isNull);
      expect(manager.getKeys('app.exit'), <String>['ctrl+q']);

      path.writeAsStringSync('[]\n');
      manager.reload();
      expect(
        manager.getLoadError(),
        'Invalid keybindings file ${path.path}: expected a JSON object',
      );
    });
  });
}
