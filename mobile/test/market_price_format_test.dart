import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/market/market.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/localization.dart';

Future<String> _price(
  WidgetTester tester,
  String locale,
  int amount,
  String unit,
) async {
  late String price;
  await tester.pumpWidget(
    UiTranslations(
      key: ValueKey(locale),
      locale: locale,
      messages: const {},
      child: Builder(
        builder: (context) {
          price = formatMarketPrice(context, amount, unit);
          return const SizedBox();
        },
      ),
    ),
  );
  return price;
}

void main() {
  for (final (locale, dong, dollar) in [
    ('vi', '1.234.567đ', '1.234.567 USD'),
    ('en', '1,234,567đ', '1,234,567 USD'),
    ('zh', '1,234,567đ', '1,234,567 USD'),
    ('ja', '1,234,567đ', '1,234,567 USD'),
    ('ko', '1,234,567đ', '1,234,567 USD'),
  ]) {
    testWidgets('groups a price like $locale', (tester) async {
      expect(await _price(tester, locale, 1234567, 'VND'), dong);
      expect(await _price(tester, locale, 1234567, 'USD'), dollar);
      expect(await _price(tester, locale, 0, 'vnd'), '0đ');
    });
  }

  testWidgets('every app language can show a price', (tester) async {
    for (final locale in languageCatalog.keys) {
      expect(await _price(tester, locale, 32000, 'VND'), endsWith('đ'));
      expect(tester.takeException(), isNull, reason: locale);
    }
  });
}
