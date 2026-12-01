/// Differential parity tests for string `format` checks.
///
/// Runs the Dart format checkers against the official JSON-Schema-Test-Suite
/// draft-07 optional/format fixtures, matching the upstream TypeScript format
/// validators for the ported format set.
library;

import 'dart:convert';
import 'dart:io';

import 'package:pi/schema.dart';
import 'package:test/test.dart';

void main() {
  final dir = Directory('test/schema/fixtures/draft7/optional/format');
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  test('format fixtures exist', () {
    expect(files, isNotEmpty);
  });

  for (final file in files) {
    test('${file.uri.pathSegments.last} matches the test suite', () {
      final groups = (jsonDecode(file.readAsStringSync()) as List<Object?>)
          .cast<Map<String, Object?>>();
      var cases = 0;
      for (final group in groups) {
        final schema = group['schema'] as Map<String, Object?>;
        final name = schema['format'] as String;
        for (final t
            in (group['tests'] as List<Object?>).cast<Map<String, Object?>>()) {
          final data = t['data'];
          final expected = t['valid'] as bool;
          // `format` only constrains strings; non-string data is always valid.
          final actual = data is String ? checkFormat(name, data) : true;
          expect(actual, isNotNull, reason: 'unknown format $name');
          expect(actual, expected,
              reason: '${group['description']} / ${t['description']}');
          cases++;
        }
      }
      expect(cases, greaterThan(0));
    });
  }

  // pi#116: the uri/uri-reference/uri-template regexes carry nested
  // quantifiers `(?:X*)*` whose worst-case work grows with the input length.
  // A shared length short-circuit bounds that work: an over-long value is
  // rejected outright instead of running the regex. The cap is
  // defense-in-depth — no catastrophic backtracking has been measured on
  // Dart's RegExp engine — but it bounds the worst case regardless.
  group('uri-family length guard (pi#116)', () {
    // Each over-long value is VALID if the regex runs, so the length guard
    // alone is what rejects it: removing the guard flips these to true. The
    // template case uses a brace so it exercises the `{...}` variable arm, not
    // just the literal-character arm, and is distinct from the reference case.
    final overlongRef = 'a' * 4096; // a valid relative reference
    final overlongUri = 'scheme:${'a' * 4096}'; // a valid absolute URI
    final overlongTemplate = '{${'a' * 4090}}'; // a valid template (brace arm)
    test('isUri rejects a value longer than the cap', () {
      expect(isUri(overlongUri), isFalse);
    });
    test('isUriReference rejects a value longer than the cap', () {
      expect(isUriReference(overlongRef), isFalse);
    });
    test('isUriTemplate rejects a value longer than the cap', () {
      expect(isUriTemplate(overlongTemplate), isFalse);
    });
    // Each callable's boundary is pinned independently: a value of exactly the
    // cap (2048 code units) is accepted and one code unit more is rejected, so
    // an off-by-one (`<=` -> `<`) in any single guard fails its own case.
    test('isUri accepts a value at the cap and rejects one past it', () {
      expect(isUri('scheme:${'a' * (2048 - 'scheme:'.length)}'), isTrue);
      expect(isUri('scheme:${'a' * (2049 - 'scheme:'.length)}'), isFalse);
    });
    test('isUriReference accepts a value at the cap and rejects one past it',
        () {
      expect(isUriReference('a' * 2048), isTrue);
      expect(isUriReference('a' * 2049), isFalse);
    });
    test('isUriTemplate accepts a value at the cap and rejects one past it',
        () {
      expect(isUriTemplate('a' * 2048), isTrue);
      expect(isUriTemplate('a' * 2049), isFalse);
    });
  });
}
