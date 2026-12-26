import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/utils/locale_number.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/localization.dart';

Future<String> _decimal(
  WidgetTester tester,
  String locale,
  num value, [
  int digits = 1,
]) async {
  late String shown;
  await tester.pumpWidget(
    UiTranslations(
      key: UniqueKey(),
      locale: locale,
      messages: const {},
      child: Builder(
        builder: (context) {
          shown = localeDecimal(context, value, digits: digits);
          return const SizedBox();
        },
      ),
    ),
  );
  return shown;
}

void main() {
  testWidgets('decimals follow the app language', (tester) async {
    expect(await _decimal(tester, 'vi', 4.5), '4,5');
    expect(await _decimal(tester, 'vi', 1234.5, 2), '1.234,50');
    for (final locale in ['en', 'zh', 'ja', 'ko']) {
      expect(await _decimal(tester, locale, 4.5), '4.5');
      expect(await _decimal(tester, locale, 1234.5, 2), '1,234.50');
    }
    expect(await _decimal(tester, 'vi', 0), '0,0');
    expect(await _decimal(tester, 'vi', 12.4, 0), '12');
  });

  testWidgets('every app language can show a decimal', (tester) async {
    for (final locale in languageCatalog.keys) {
      expect(await _decimal(tester, locale, 1.5), isNotEmpty);
      expect(tester.takeException(), isNull, reason: locale);
    }
  });

  testWidgets('compact counts move from thousands to millions', (tester) async {
    for (final (count, vi, en) in [
      (999, '999', '999'),
      (1000, '1K', '1K'),
      (4249, '4,2K', '4.2K'),
      (24800, '24,8K', '24.8K'),
      (999949, '999,9K', '999.9K'),
      (999950, '1M', '1M'),
      (1000000, '1M', '1M'),
      (1234567, '1,2M', '1.2M'),
    ]) {
      for (final (locale, shown) in [('vi', vi), ('en', en)]) {
        await tester.pumpWidget(
          UiTranslations(
            key: UniqueKey(),
            locale: locale,
            messages: const {},
            child: Builder(
              builder: (context) => Text(
                compactCount(context, count),
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        );
        expect(find.text(shown), findsOneWidget, reason: '$locale $count');
      }
    }
  });
}
