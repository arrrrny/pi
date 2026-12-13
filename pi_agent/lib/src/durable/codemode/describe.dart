// The code-mode description helpers: the namespace each tool belongs to and
// the namespaces a set of extensions declares.
//
// Port of `packages/durable/src/codemode/describe.ts` (`namespacesOf` and
// `declaredNamespaces`) at upstream `7cf495dd7a90b837afe3ca5eaf35180f561e4b8f`.
// The rest of the file (the discovery catalog and the section renderer) is a
// later slice.
library;

import '../harness/types.dart';

/// The namespace of each tool the extensions bring, by tool name: its own
/// [ToolRegistration.namespace], else its extension's. A tool several
/// extensions name belongs to the first one's (with none when it and the first
/// declare none).
Map<String, ToolNamespace> namespacesOf(
    List<Extension<ToolRegistration>> extensions) {
  final namespaces = <String, ToolNamespace>{};
  final seen = <String>{};
  for (final extension in extensions) {
    for (final tool in extension.tools ?? const <ToolRegistration>[]) {
      if (!seen.add(tool.name)) continue;
      final namespace = tool.namespace ?? extension.namespace;
      if (namespace != null) namespaces[tool.name] = namespace;
    }
  }
  return namespaces;
}

/// The namespaces the extensions declare, theirs and their tools' own, by
/// name (the first declaration of a name wins), sorted by name.
List<ToolNamespace> declaredNamespaces(
    List<Extension<ToolRegistration>> extensions) {
  final byName = <String, ToolNamespace>{};
  void declare(ToolNamespace? namespace) {
    if (namespace != null && !byName.containsKey(namespace.name)) {
      byName[namespace.name] = namespace;
    }
  }

  for (final extension in extensions) {
    declare(extension.namespace);
    for (final tool in extension.tools ?? const <ToolRegistration>[]) {
      declare(tool.namespace);
    }
  }
  return byName.values.toList()..sort((a, b) => a.name.compareTo(b.name));
}
