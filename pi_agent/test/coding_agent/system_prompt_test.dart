// The model section of the system prompt: the prompt names the model the
// request goes to, so a model switch is reflected on the next request.
//
// Mirrors `packages/coding-agent/test/system-prompt.test.ts` and
// `test/system-prompt-updates.test.ts` at upstream
// `7cf495dd7a90b837afe3ca5eaf35180f561e4b8f`.
import 'package:pi/coding_agent.dart';
import 'package:test/test.dart';

void main() {
  group('renderModelSection', () {
    test('names the model with its id when the name differs', () {
      expect(
        renderModelSection(const SystemPromptModel(
          id: 'qwen/qwen4-35b-a3b',
          name: 'Qwen4 35B A3B',
          provider: 'openrouter',
        )),
        'You are powered by the model Qwen4 35B A3B '
        '(id: qwen/qwen4-35b-a3b, provider: openrouter).',
      );
    });

    test('omits the id when name and id are equal', () {
      expect(
        renderModelSection(const SystemPromptModel(
          id: 'faux-1',
          name: 'faux-1',
          provider: 'faux',
        )),
        'You are powered by the model faux-1 (provider: faux).',
      );
    });
  });

  group('formatModelSection', () {
    test('wraps the sentence in a model tag', () {
      expect(
        formatModelSection(const SystemPromptModel(
          id: 'faux-2',
          name: 'Two',
          provider: 'faux',
        )),
        '<model>\n'
        'You are powered by the model Two (id: faux-2, provider: faux).\n'
        '</model>',
      );
    });

    test('is null without a model, so no section is rendered', () {
      expect(formatModelSection(null), isNull);
    });
  });

  group('withModelSection', () {
    test('appends the section after a custom prompt', () {
      expect(
        withModelSection(
          'You are Exact.',
          const SystemPromptModel(id: 'm', name: 'm', provider: 'p'),
        ),
        'You are Exact.\n\n'
        '<model>\n'
        'You are powered by the model m (provider: p).\n'
        '</model>',
      );
    });

    test('returns the section alone for an empty prompt', () {
      expect(
        withModelSection(
          '',
          const SystemPromptModel(id: 'm', name: 'm', provider: 'p'),
        ),
        '<model>\n'
        'You are powered by the model m (provider: p).\n'
        '</model>',
      );
    });

    test('leaves the prompt untouched without a model', () {
      expect(withModelSection('You are Exact.', null), 'You are Exact.');
    });
  });
}
