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
  // quantifiers `(X*)*` that backtrack catastrophically on a long non-matching
  // input. A shared length short-circuit rejects an over-long value outright
  // instead of running the regex, so a crafted value cannot pin a worker.
  group('uri-family length guard (pi#116)', () {
    // Each over-long value is VALID if the regex runs, so the length guard
    // alone is what rejects it: removing the guard flips these to true.
    final overlongRef = 'a' * 4096; // a valid relative reference
    final overlongUri = 'scheme:${'a' * 4096}'; // a valid absolute URI
    final overlongTemplate = 'a' * 4096; // a valid template (literal chars)
    test('isUri rejects a value longer than the cap', () {
      expect(isUri(overlongUri), isFalse);
    });
    test('isUriReference rejects a value longer than the cap', () {
      expect(isUriReference(overlongRef), isFalse);
    });
    test('isUriTemplate rejects a value longer than the cap', () {
      expect(isUriTemplate(overlongTemplate), isFalse);
    });
    test('a value at the cap is still matched by the regex', () {
      // Exactly at the cap the guard does not fire; a plain relative reference
      // of this length is accepted.
      final atCap = 'a' * 2048;
      expect(isUriReference(atCap), isTrue);
    });
  });
}
