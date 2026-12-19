import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _TranslationApi extends DemoApi {
  final writes = <Json>[];

  _TranslationApi() {
    stories.clear();
    messages[2] = [message(201, 2, 1, 'Minh Anh', 'Nội dung do tôi gửi')];
    rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
    preferences.addAll({
      'targetLanguage': 'vi',
      'autoTranslate': false,
      'appLocale': 'vi',
    });
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'PUT' && path == '/api/preferences') {
      writes.add({...body!});
    }
    return super.request(method, path, body);
  }
}

final _sheet = find.byKey(const ValueKey('chat-translation-sheet'));
final _language = find.byKey(const ValueKey('chat-translation-language'));
final _toggle = find.byKey(const ValueKey('chat-auto-translate'));

Future<void> _openSettings(
  WidgetTester tester, {
  String entryLabel = 'Dịch AI',
}) async {
  await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
  await tester.pumpAndSettle();
  final entry = find.text(entryLabel);
  await tester.scrollUntilVisible(
    entry,
    85,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('chat-info-panel')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(entry.hitTestable());
  await tester.pumpAndSettle();
  expect(_sheet, findsOneWidget);
}

Future<void> _showLanguages(WidgetTester tester) async {
  await tester.ensureVisible(_language);
  await tester.pumpAndSettle();
  await tester.tap(_language.hitTestable());
  await tester.pumpAndSettle();
  expect(find.text('English'), findsOneWidget);
}

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'ST-02b existing translation preferences stay reachable at $width',
      (tester) async {
        final height = width == 320 ? 440.0 : 740.0;
        tester.view.physicalSize = Size(width, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (width == 320) {
          tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
          addTearDown(
            tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
          );
        }
        final api = _TranslationApi();
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('rail-room-2')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        await _openSettings(tester);
        tester.view.physicalSize = Size(width, height);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'compact translation sheet',
        );
        expect(tester.getSize(_sheet).height, lessThanOrEqualTo(height * .8));
        expect(tester.getSize(_language).height, greaterThanOrEqualTo(56));
        expect(tester.widget<Switch>(_toggle).value, isFalse);
        await _showLanguages(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'nested language picker',
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(_sheet, findsOneWidget);
        expect(api.writes, isEmpty);

        await _showLanguages(tester);
        await tester.tap(find.text('English').hitTestable());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(api.writes.single, {
          'targetLanguage': 'en',
          'autoTranslate': false,
          'appLocale': 'vi',
        });
        expect(
          find.descendant(of: _language, matching: find.text('English')),
          findsOneWidget,
        );
        await tester.ensureVisible(_toggle);
        await tester.pumpAndSettle();
        await tester.tap(_toggle.hitTestable());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(api.writes, hasLength(2));
        expect(api.writes.last, {
          'targetLanguage': 'en',
          'autoTranslate': true,
          'appLocale': 'vi',
        });
        expect(api.preferences['autoTranslate'], isTrue);
        expect(api.preferences['targetLanguage'], 'en');
        expect(api.preferences['appLocale'], 'vi');

        await tester.tap(find.byKey(const ValueKey('chat-translation-close')));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
        tester.view.physicalSize = Size(width, 740);
        await tester.pumpAndSettle();
        await _openSettings(tester);
        expect(tester.widget<Switch>(_toggle).value, isTrue);
        expect(
          find.descendant(of: _language, matching: find.text('English')),
          findsOneWidget,
        );
        expect(api.writes, hasLength(2));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  }

  for (final (locale, entry, title) in [
    ('en', 'AI translation', 'AI translation settings'),
    ('ja', 'AI翻訳', 'AI翻訳の設定'),
    ('zh', 'AI 翻译', 'AI 翻译设置'),
    ('ko', 'AI 번역', 'AI 번역 설정'),
  ]) {
    testWidgets('ST-02b translation sheet follows app locale: $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _TranslationApi()..preferences['appLocale'] = locale;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _openSettings(tester, entryLabel: entry);
      expect(
        find.descendant(of: _sheet, matching: find.text(title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _sheet, matching: find.text('Cài đặt dịch AI')),
        findsNothing,
      );
      expect(tester.widget<Switch>(_toggle).value, isFalse);
      expect(api.writes, isEmpty);
      await tester.tap(find.byKey(const ValueKey('chat-translation-close')));
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    });
  }
}
