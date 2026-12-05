// Loading user keybindings from `keybindings.json`, with a load error the
// caller surfaces as a warning when the file cannot be parsed.
//
// Faithful port of the file-loading behavior of
// `packages/coding-agent/src/core/keybindings.ts` at upstream
// `800bd82733d8ef7bbface0d9dc687b9bb857af19` (`loadRawConfig`,
// `migrateKeybindingsConfig`, `toKeybindingsConfig`, `KeybindingsManager`).
// The behavioral change in this sync is #12818: invalid JSON in
// `~/.pi/agent/keybindings.json` used to be dropped with no message; the
// manager now keeps a load error (file path + parse message) that the caller
// shows as a startup/`/reload` warning, and a top-level value that is not an
// object (for example an array) is reported as `expected a JSON object`
// instead of being ignored.
//
// The upstream manager extends the TUI `KeybindingsManager` (key
// normalization, conflict detection, `matchesKey`). Those are a TUI concern
// not yet ported to Dart; this file ports only the config-file loading layer
// the #12818 change touches, with the resolved-keys lookup the load path
// needs.
//
// Two upstream steps are intentionally omitted in this TUI-subset port, so the
// divergence is explicit rather than silent:
//   - `toKeybindingsConfig` (schema validation and the `$schema` skip) is not
//     ported. A binding value of the wrong type (for example a number) is kept
//     and normalized to an empty key list by [_normalizeKeys] instead of being
//     dropped by schema validation.
//   - The migration table ([_keybindingNameMigrations]) carries only
//     `exit -> app.exit`, not the full upstream `KEYBINDING_NAME_MIGRATIONS`
//     tui/app catalog. A config using any other legacy id (for example
//     `submit` or `interrupt`) is kept as-is and then dropped by [_resolveKeys],
//     which iterates only the defined [keybindings].

import 'dart:convert';
import 'dart:io';

/// The default `app.exit` binding: `ctrl+d`.
const String _defaultAppExit = 'ctrl+d';

/// A single keybinding definition: the default keys and a description.
class KeybindingDefinition {
  /// The default keys for the binding when the user config omits it.
  final List<String> defaultKeys;

  /// A human-readable description of the binding.
  final String? description;

  /// Creates a keybinding definition.
  const KeybindingDefinition({required this.defaultKeys, this.description});
}

/// The built-in keybinding definitions keyed by binding id.
///
/// Only the subset the load path resolves is defined here; the full TUI/app
/// catalog is a separate port.
const Map<String, KeybindingDefinition> keybindings =
    <String, KeybindingDefinition>{
  'app.exit': KeybindingDefinition(
      defaultKeys: <String>[_defaultAppExit],
      description: 'Exit when editor is empty'),
};

/// The result of reading the raw config file: either a parsed object or an
/// error message.
class _RawConfigLoadResult {
  /// The parsed top-level object, or null when the file is absent.
  final Map<String, dynamic>? config;

  /// The parse/shape error, or null on success.
  final String? error;

  const _RawConfigLoadResult({this.config, this.error});
}

/// Reads and parses the config file at [path], stripping a leading BOM.
///
/// Returns an empty result when the file does not exist, an error result when
/// the JSON is malformed or not a top-level object, and the parsed object
/// otherwise.
_RawConfigLoadResult _loadRawConfig(String path) {
  final file = File(path);
  if (!file.existsSync()) return const _RawConfigLoadResult();
  try {
    var text = file.readAsStringSync();
    if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
      text = text.substring(1);
    }
    final parsed = jsonDecode(text);
    if (parsed is! Map<String, dynamic>) {
      return const _RawConfigLoadResult(error: 'expected a JSON object');
    }
    return _RawConfigLoadResult(config: parsed);
  } catch (error) {
    return _RawConfigLoadResult(error: error.toString());
  }
}

/// Renames legacy keybinding ids to their current names.
///
/// Port of `KEYBINDING_NAME_MIGRATIONS` for the subset defined here; an
/// unknown id is kept as-is.
const Map<String, String> _keybindingNameMigrations = <String, String>{
  'exit': 'app.exit',
};

/// Migrates legacy keybinding names in [rawConfig] to current names.
///
/// Returns the migrated config with keys ordered by the definition order first
/// and any extras sorted after. The bool reports whether any rename happened.
({Map<String, dynamic> config, bool migrated}) migrateKeybindingsConfig(
  Map<String, dynamic> rawConfig,
) {
  final config = <String, dynamic>{};
  var migrated = false;

  for (final entry in rawConfig.entries) {
    final key = entry.key;
    final nextKey = _keybindingNameMigrations[key] ?? key;
    if (nextKey != key) migrated = true;
    if (key != nextKey && rawConfig.containsKey(nextKey)) {
      migrated = true;
      continue;
    }
    config[nextKey] = entry.value;
  }

  return (config: _orderKeybindingsConfig(config), migrated: migrated);
}

/// Orders [config] by the definition order, then any extras sorted.
Map<String, dynamic> _orderKeybindingsConfig(Map<String, dynamic> config) {
  final ordered = <String, dynamic>{};
  for (final key in keybindings.keys) {
    if (config.containsKey(key)) ordered[key] = config[key];
  }
  final extras = config.keys.where((key) => !ordered.containsKey(key)).toList()
    ..sort();
  for (final key in extras) {
    ordered[key] = config[key];
  }
  return ordered;
}

/// Normalizes a binding value (a single key or a list of keys) to a key list.
List<String> _normalizeKeys(dynamic value) {
  if (value is String) return <String>[value];
  if (value is List) return value.whereType<String>().toList();
  return const <String>[];
}

/// Manages user keybindings loaded from a `keybindings.json` file.
///
/// A load error is kept and surfaced through [getLoadError] so the caller can
/// warn when the file could not be used; the manager falls back to the
/// built-in defaults in that case.
class KeybindingsManager {
  /// The path the bindings were loaded from, or null when none was given.
  final String? configPath;

  Map<String, List<String>> _keysById;
  String? _loadError;

  KeybindingsManager._({
    required Map<String, List<String>> keysById,
    this.configPath,
    String? loadError,
  })  : _keysById = keysById,
        _loadError = loadError;

  /// Creates a manager that loads `keybindings.json` from [agentDir].
  ///
  /// When the file is missing the defaults apply with no error; when it is
  /// malformed [getLoadError] returns the warning and the defaults apply.
  factory KeybindingsManager.create(String agentDir) {
    final configPath = '$agentDir/keybindings.json';
    final result = _loadFromFile(configPath);
    return KeybindingsManager._(
      keysById: result.keysById,
      configPath: configPath,
      loadError: result.error,
    );
  }

  /// The keys bound to [keybinding], falling back to the definition default.
  List<String> getKeys(String keybinding) {
    return List<String>.unmodifiable(_keysById[keybinding] ?? const <String>[]);
  }

  /// The warning for a keybindings file that could not be used, or null when
  /// it loaded or does not exist.
  String? getLoadError() => _loadError;

  /// Reloads the bindings from [configPath], updating the load error.
  void reload() {
    final path = configPath;
    if (path == null) return;
    final result = _loadFromFile(path);
    _keysById = result.keysById;
    _loadError = result.error;
  }

  static ({Map<String, List<String>> keysById, String? error}) _loadFromFile(
      String path) {
    final raw = _loadRawConfig(path);
    if (raw.error != null) {
      return (
        keysById: _defaultKeysById(),
        error: 'Invalid keybindings file $path: ${raw.error}',
      );
    }
    final config = raw.config;
    if (config == null) {
      return (keysById: _defaultKeysById(), error: null);
    }
    final migrated = migrateKeybindingsConfig(config).config;
    return (keysById: _resolveKeys(migrated), error: null);
  }

  static Map<String, List<String>> _defaultKeysById() {
    return _resolveKeys(const <String, dynamic>{});
  }

  static Map<String, List<String>> _resolveKeys(
      Map<String, dynamic> userConfig) {
    final keysById = <String, List<String>>{};
    for (final entry in keybindings.entries) {
      final userKeys = userConfig[entry.key];
      keysById[entry.key] = userKeys == null
          ? List<String>.from(entry.value.defaultKeys)
          : _normalizeKeys(userKeys);
    }
    return keysById;
  }
}
