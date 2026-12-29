import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/home_shell.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/presentation/chat_rich_actions.dart';
import 'package:soco/widgets.dart';

void main() {
  testWidgets('dates follow the language chosen in the app at once', (
    tester,
  ) async {
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pump(const Duration(seconds: 1));

    final date = DateTime(2026, 12, 5, 9, 7);
    for (final (code, short, compact) in [
      ('vi', '5 thg 12', '5/12/2026'),
      ('en', 'Dec 5', '12/5/2026'),
      ('zh', '12月5日', '2026/12/5'),
      ('ja', '12月5日', '2026/12/5'),
      ('ko', '12월 5일', '2026. 12. 5.'),
      ('vi', '5 thg 12', '5/12/2026'),
    ]) {
      final shell = tester.widget<HomeShell>(find.byType(HomeShell));
      shell.onLocaleChanged(code);
      await tester.pump();
      final context = tester.element(find.byType(HomeShell));
      final dates = MaterialLocalizations.of(context);
      expect(Localizations.localeOf(context), Locale(code));
      expect(dates.formatShortMonthDay(date), short, reason: code);
      expect(displayDateTime(context, date.toString()), '09:07 · $compact');
      expect(chatDateTime(context, date), '$compact · 09:07');
    }
    // Lets the requests of the demo account finish.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'picker languages have dates and switching locale updates direction',
    (tester) async {
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pump(const Duration(seconds: 1));
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));

      for (final locale in app.supportedLocales) {
        for (final delegate in app.localizationsDelegates!) {
          expect(delegate.isSupported(locale), isTrue, reason: '$locale');
        }
      }
      expect(
        app.supportedLocales.map((locale) => locale.languageCode),
        languageCatalog.keys,
      );

      for (final code in [
        'ar',
        'ur',
        'fa',
        'he',
        'vi',
        'en',
        'zh',
        'ja',
        'ko',
      ]) {
        tester.widget<HomeShell>(find.byType(HomeShell)).onLocaleChanged(code);
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(HomeShell));
        expect(Localizations.localeOf(context), Locale(code));
        final rtl = const {'ar', 'ur', 'fa', 'he'}.contains(code);
        expect(
          Directionality.of(context),
          rtl ? TextDirection.rtl : TextDirection.ltr,
          reason: code,
        );
      }
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
