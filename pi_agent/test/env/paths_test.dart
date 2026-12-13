// The platform layout of Pi's and pi-env's folders, checked against the cases
// of upstream's shared fixture `packages/env/docs/platform-paths.json`.
//
// Port of `packages/env/test/paths.test.ts` at the pinned upstream SHA.

import 'package:pi/execution_env.dart';
import 'package:test/test.dart';

typedef _Case = ({
  String name,
  String platform,
  String home,
  Map<String, String> env,
  Map<String, String> pi,
  Map<String, String> envPaths,
  String tools,
});

final List<_Case> _cases = <_Case>[
  (
    name: "macOS: Apple's folders, no variable read",
    platform: 'darwin',
    home: '/Users/ada',
    env: {
      'XDG_CONFIG_HOME': '/elsewhere/config',
      'XDG_DATA_HOME': '/elsewhere/share',
      'XDG_STATE_HOME': '/elsewhere/state',
      'XDG_CACHE_HOME': '/elsewhere/cache',
    },
    pi: {
      'config': '/Users/ada/.config/pi/pis/work',
      'data': '/Users/ada/Library/Application Support/Pi/Pis/work',
      'state': '/Users/ada/Library/Logs/Pi/Pis/work',
      'cache': '/Users/ada/Library/Caches/Pi/Pis/work',
    },
    envPaths: {
      'data': '/Users/ada/Library/Application Support/Pi/Env',
      'state': '/Users/ada/Library/Logs/Pi/Env',
    },
    tools: '/Users/ada/Library/Application Support/Pi/Tools',
  ),
  (
    name: 'Linux: the XDG defaults',
    platform: 'linux',
    home: '/home/ada',
    env: {},
    pi: {
      'config': '/home/ada/.config/pi/pis/default',
      'data': '/home/ada/.local/share/pi/pis/default',
      'state': '/home/ada/.local/state/pi/pis/default',
      'cache': '/home/ada/.cache/pi/pis/default',
    },
    envPaths: {
      'data': '/home/ada/.local/share/pi/env',
      'state': '/home/ada/.local/state/pi/env',
    },
    tools: '/home/ada/.local/share/pi/tools',
  ),
  (
    name:
        "Linux: absolute XDG variables move a Pi's kinds; pi-env follows none",
    platform: 'linux',
    home: '/home/ada',
    env: {
      'XDG_CONFIG_HOME': '/srv/ada/config',
      'XDG_DATA_HOME': '/srv/ada/share',
      'XDG_STATE_HOME': '/srv/ada/state',
      'XDG_CACHE_HOME': '/srv/ada/cache',
    },
    pi: {
      'config': '/srv/ada/config/pi/pis/work',
      'data': '/srv/ada/share/pi/pis/work',
      'state': '/srv/ada/state/pi/pis/work',
      'cache': '/srv/ada/cache/pi/pis/work',
    },
    envPaths: {
      'data': '/home/ada/.local/share/pi/env',
      'state': '/home/ada/.local/state/pi/env',
    },
    tools: '/home/ada/.local/share/pi/tools',
  ),
  (
    name: 'Linux: relative and empty XDG variables are ignored',
    platform: 'linux',
    home: '/home/ada',
    env: {
      'XDG_CONFIG_HOME': 'config',
      'XDG_DATA_HOME': '',
      'XDG_STATE_HOME': './state',
      'XDG_CACHE_HOME': '~/cache',
    },
    pi: {
      'config': '/home/ada/.config/pi/pis/default',
      'data': '/home/ada/.local/share/pi/pis/default',
      'state': '/home/ada/.local/state/pi/pis/default',
      'cache': '/home/ada/.cache/pi/pis/default',
    },
    envPaths: {
      'data': '/home/ada/.local/share/pi/env',
      'state': '/home/ada/.local/state/pi/env',
    },
    tools: '/home/ada/.local/share/pi/tools',
  ),
  (
    name: 'Android: as Linux',
    platform: 'android',
    home: '/data/data/com.termux/files/home',
    env: {'XDG_DATA_HOME': '/data/data/com.termux/files/usr/share'},
    pi: {
      'config': '/data/data/com.termux/files/home/.config/pi/pis/default',
      'data': '/data/data/com.termux/files/usr/share/pi/pis/default',
      'state': '/data/data/com.termux/files/home/.local/state/pi/pis/default',
      'cache': '/data/data/com.termux/files/home/.cache/pi/pis/default',
    },
    envPaths: {
      'data': '/data/data/com.termux/files/home/.local/share/pi/env',
      'state': '/data/data/com.termux/files/home/.local/state/pi/env',
    },
    tools: '/data/data/com.termux/files/home/.local/share/pi/tools',
  ),
  (
    name: 'Windows: APPDATA and LOCALAPPDATA',
    platform: 'win32',
    home: r'C:\Users\ada',
    env: {
      'APPDATA': r'D:\Profiles\ada\Roaming',
      'LOCALAPPDATA': r'D:\Profiles\ada\Local',
      'XDG_DATA_HOME': r'C:\elsewhere',
    },
    pi: {
      'config': r'D:\Profiles\ada\Roaming\Pi\Pis\work',
      'data': r'D:\Profiles\ada\Local\Pi\Pis\work',
      'state': r'D:\Profiles\ada\Local\Pi\Logs\Pis\work',
      'cache': r'D:\Profiles\ada\Local\Pi\Cache\Pis\work',
    },
    envPaths: {
      'data': r'D:\Profiles\ada\Local\Pi\Env',
      'state': r'D:\Profiles\ada\Local\Pi\Logs\Env',
    },
    tools: r'D:\Profiles\ada\Local\Pi\Tools',
  ),
  (
    name: 'Windows: without the variables, their defaults under the home',
    platform: 'win32',
    home: r'C:\Users\ada',
    env: {'APPDATA': 'Roaming'},
    pi: {
      'config': r'C:\Users\ada\AppData\Roaming\Pi\Pis\default',
      'data': r'C:\Users\ada\AppData\Local\Pi\Pis\default',
      'state': r'C:\Users\ada\AppData\Local\Pi\Logs\Pis\default',
      'cache': r'C:\Users\ada\AppData\Local\Pi\Cache\Pis\default',
    },
    envPaths: {
      'data': r'C:\Users\ada\AppData\Local\Pi\Env',
      'state': r'C:\Users\ada\AppData\Local\Pi\Logs\Env',
    },
    tools: r'C:\Users\ada\AppData\Local\Pi\Tools',
  ),
];

void main() {
  // Each case: pi-env's folders exactly, and a Pi's folders one name below the
  // family folder of their kind.
  for (final testCase in _cases) {
    group(testCase.name, () {
      test('envPathsOn', () {
        final paths =
            envPathsOn(testCase.platform, testCase.env, testCase.home);
        expect(paths.data, testCase.envPaths['data']);
        expect(paths.state, testCase.envPaths['state']);
        expect(paths.tools, testCase.tools);
      });

      test('piFoldersOn', () {
        final folders =
            piFoldersOn(testCase.platform, testCase.env, testCase.home);
        final separator = testCase.platform == 'win32' ? r'\' : '/';
        final kinds = <String, String>{
          'config': folders.config,
          'data': folders.data,
          'state': folders.state,
          'cache': folders.cache,
        };
        for (final entry in kinds.entries) {
          final path = testCase.pi[entry.key]!;
          expect(path.startsWith(entry.value), isTrue,
              reason: '${entry.key}: $path starts with ${entry.value}');
          // "", the Pis' folder, the Pi's name.
          expect(
              path.substring(entry.value.length).split(separator), hasLength(3),
              reason: entry.key);
        }
      });
    });
  }

  group('remoteToolsDir', () {
    final cases = <(String, String, String, String?, String)>[
      (
        'macOS',
        'darwin',
        '/Users/ada',
        null,
        '/Users/ada/Library/Application Support/Pi/Tools'
      ),
      ('Linux', 'linux', '/home/ada', null, '/home/ada/.local/share/pi/tools'),
      ('Android', 'android', '/h', null, '/h/.local/share/pi/tools'),
      (
        'Windows',
        'windows',
        r'C:\Users\ada',
        null,
        r'C:\Users\ada\AppData\Local\Pi\Tools'
      ),
      (
        'Windows, LOCALAPPDATA',
        'windows',
        r'C:\Users\ada',
        r'D:\Local',
        r'D:\Local\Pi\Tools'
      ),
    ];
    for (final (name, platform, home, dataHome, tools) in cases) {
      test(name, () {
        expect(
            remoteToolsDir(platform: platform, home: home, dataHome: dataHome),
            tools);
      });
    }
  });
}
