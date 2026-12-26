import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/core/i18n/travel_badge_messages.dart';
import 'package:soco/localization.dart';

const _locales = ['vi', 'en', 'zh', 'ja', 'ko'];

Set<String> _variables(String text) =>
    RegExp(r'\{\w+\}').allMatches(text).map((match) => match[0]!).toSet();

/// Keys per language of a private `<locale>: {...}` table in localization.dart.
Map<String, Set<String>> _privateKeys(String source, String table) {
  final start = source.indexOf('const $table =');
  final end = source.indexOf('\n};', start);
  expect(start, isNonNegative, reason: table);
  final keys = <String, Set<String>>{};
  var locale = '';
  for (final line in source.substring(start, end).split('\n')) {
    final heading = RegExp(
      r"^  '(\w+)': (?:<String, String>)?\{",
    ).firstMatch(line);
    if (heading != null) keys[locale = heading[1]!] = {};
    final key = RegExp(r"^    '([^']+)':").firstMatch(line);
    if (key != null) keys[locale]!.add(key[1]!);
  }
  return keys;
}

/// Keys that are in no table on purpose.
const _withFallback = {
  // The chat information sheet falls back to the ui.* key next to it.
  'chat.changeChannelPhoto',
  'chat.changeGroupPhoto',
};

/// Arguments of the call whose opening bracket is at [open].
String _arguments(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')' && --depth == 0) return source.substring(open, i);
  }
  return source.substring(open);
}

/// Keys written out in translation calls, with the files that use them. Keys
/// built at run time, or passed through a variable, are not covered.
Map<String, Set<String>> _calledKeys() {
  final call = RegExp(r'\b(?:tr|t|_t|copy|label|count|text)\(');
  final literal = RegExp(r"(==\s*|!=\s*)?'([a-z]\w*(?:\.\w+)+)'");
  final keys = <String, Set<String>>{};
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    final source = file.readAsStringSync();
    for (final match in call.allMatches(source)) {
      final arguments = _arguments(source, match.end - 1);
      for (final key in literal.allMatches(arguments)) {
        if (key[1] == null) (keys[key[2]!] ??= {}).add(file.path);
      }
    }
  }
  return keys;
}

void main() {
  test('every key written in a translation call is in a table', () {
    final source = File(
      'lib/localization.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final known = {
      ...?screenMessages['vi']?.keys,
      ...?travelBadgeMessages['vi']?.keys,
      ...?_privateKeys(source, '_localControlMessages')['vi'],
      ...?_privateKeys(source, '_securityFallback')['vi'],
      ...uiSourceMessages.keys,
    };
    final called = _calledKeys();
    expect(called.length, greaterThan(1000));
    final missing = {
      for (final MapEntry(:key, value: files) in called.entries)
        if (!known.contains(key)) key: files,
    };
    expect(
      missing.keys.toSet().difference(_withFallback),
      isEmpty,
      reason: '$missing',
    );
    expect(
      _withFallback.difference(missing.keys.toSet()),
      isEmpty,
      reason: 'No longer needed in _withFallback',
    );
  });

  testWidgets('every key has all five languages with the same variables', (
    tester,
  ) async {
    final source = File(
      'lib/localization.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final controls = _privateKeys(source, '_localControlMessages');
    final security = _privateKeys(source, '_securityFallback');
    final keys = {
      for (final locale in _locales) ...{
        ...?screenMessages[locale]?.keys,
        ...?travelBadgeMessages[locale]?.keys,
        ...?controls[locale],
        ...?security[locale],
      },
      ...uiSourceMessages.keys,
      ...demoEnglishBundle.keys,
    };
    expect(keys.length, greaterThan(2500));

    final problems = <String>[];
    final texts = <String, Map<String, String>>{};
    for (final locale in _locales) {
      final own = {
        ...?screenMessages[locale]?.keys,
        ...?travelBadgeMessages[locale]?.keys,
        ...?controls[locale],
        ...?security[locale],
        if (locale == 'vi') ...uiSourceMessages.keys,
        if (locale == 'en') ...demoEnglishBundle.keys,
      };
      problems.addAll(keys.difference(own).map((key) => '$locale has no $key'));
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: locale == 'en' ? demoEnglishBundle : const {},
          child: Builder(
            builder: (context) {
              texts[locale] = {for (final key in keys) key: tr(context, key)};
              return const SizedBox();
            },
          ),
        ),
      );
    }
    for (final key in keys) {
      final variables = _variables(texts['vi']![key]!);
      for (final locale in _locales) {
        final text = texts[locale]![key]!;
        if (text.trim().isEmpty) problems.add('$locale $key is empty');
        final own = _variables(text);
        if (own.length != variables.length || !own.containsAll(variables)) {
          problems.add('$locale $key has $own instead of $variables');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
