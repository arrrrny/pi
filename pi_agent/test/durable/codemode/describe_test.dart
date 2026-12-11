// The code-mode namespace helpers: a tool's own namespace over its
// extension's, and the namespaces a set of extensions declares.
//
// Port of the `namespacesOf`/`declaredNamespaces` cases in
// `packages/durable/test/codemode-describe.test.ts` at upstream
// `7cf495dd7a90b837afe3ca5eaf35180f561e4b8f`.

import 'package:pi/durable.dart';
import 'package:test/test.dart';

const ToolNamespace _github =
    ToolNamespace(name: 'mcp__github', description: 'GitHub MCP server');
const ToolNamespace _slack =
    ToolNamespace(name: 'mcp__slack', description: 'Slack MCP server');
const ToolNamespace _mcp = ToolNamespace(name: 'mcp', description: 'MCP');

ToolRegistration _tool(String name, {ToolNamespace? namespace}) =>
    ToolRegistration(
      name: name,
      description: '$name tool',
      parameters: null,
      execute: (args, api, context) async =>
          const ToolExecutionResult(output: <Object?>[]),
      namespace: namespace,
    );

Extension<ToolRegistration> _extension(
  String name, {
  ToolNamespace? namespace,
  List<ToolRegistration>? tools,
}) =>
    Extension<ToolRegistration>(name: name, namespace: namespace, tools: tools);

void main() {
  test(
      "puts a tool in its own namespace over its extension's, and lists the tools' namespaces too",
      () {
    final issues = _tool('list_issues', namespace: _github);
    final channels = _tool('list_channels', namespace: _slack);
    final other = _tool('other');
    final extensions = <Extension<ToolRegistration>>[
      _extension('mcp', namespace: _mcp, tools: [issues, channels, other]),
    ];

    final map = namespacesOf(extensions);
    expect(map['list_issues'], same(_github));
    expect(map['list_channels'], same(_slack));
    expect(map['other'], same(_mcp));

    final declared =
        declaredNamespaces(extensions).map((each) => each.name).toList();
    expect(declared, <String>['mcp', 'mcp__github', 'mcp__slack']);
  });

  test('a tool several extensions name belongs to the first one', () {
    final first = _extension('a',
        namespace: _github, tools: [_tool('x', namespace: _slack)]);
    final second = _extension('b', namespace: _slack, tools: [_tool('x')]);
    expect(namespacesOf(<Extension<ToolRegistration>>[first, second])['x'],
        same(_slack));
  });

  test('a namespace listed twice keeps its first declaration', () {
    final first = _extension('a',
        namespace: const ToolNamespace(name: 'n', description: 'first'));
    final second = _extension('b',
        namespace: const ToolNamespace(name: 'n', description: 'second'));
    expect(
        declaredNamespaces(<Extension<ToolRegistration>>[first, second])
            .single
            .description,
        'first');
  });
}
