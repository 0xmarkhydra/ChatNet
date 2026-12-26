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

void main() {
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
