import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/call_translation_settings_screen.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';

const _auto = 'chatnet.call.translation.autostart.v1';
const _lang = 'chatnet.call.target-language.v1';
const _captions = 'chatnet.call.subtitle-mode.v1';

class _CallPreferencesApi extends DemoApi {
  _CallPreferencesApi({this.offline = false});
  final bool offline;
  final calls = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    if (method == 'GET' && path == '/api/calls/translation/languages') {
      if (offline) throw StateError('catalog unavailable in fixture');
      return {
        'languages': ['fr'],
      };
    }
    throw StateError('unexpected real-call related request: $method $path');
  }
}

Future<void> _mount(
  WidgetTester tester,
  _CallPreferencesApi api,
  Size size, {
  Map<String, String> values = const {},
  VoidCallback? onBack,
  String locale = 'vi',
  ThemeData? theme,
}) async {
  FlutterSecureStorage.setMockInitialValues({...values});
  addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (size.width == 320) {
    tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
    );
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (_, child) =>
          UiTranslations(messages: const {}, locale: locale, child: child!),
      home: Scaffold(
        body: CallTranslationSettingsScreen(api: api, onBack: onBack ?? () {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String suffix) =>
    find.byKey(ValueKey('call-translation-$suffix'));

DropdownButton<String> _dropdown(WidgetTester tester, String suffix) =>
    tester.widget<DropdownButton<String>>(
      find.descendant(
        of: _field(suffix),
        matching: find.byType(DropdownButton<String>),
      ),
    );

Future<void> _tap(WidgetTester tester, Finder target) async {
  final scrollable = find
      .descendant(of: _field('screen'), matching: find.byType(Scrollable))
      .first;
  await tester.scrollUntilVisible(target, 100, scrollable: scrollable);
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('CL-08 call settings use OLED colors without enabling audio', (
    tester,
  ) async {
    final api = _CallPreferencesApi();
    addTearDown(api.dispose);
    await _mount(
      tester,
      api,
      const Size(390, 844),
      theme: buildSocoDarkTheme(),
    );
    final auto = tester.widget<SwitchListTile>(_field('auto'));
    expect(auto.value, isFalse);
    final card = tester.widget<Card>(
      find.ancestor(of: _field('auto'), matching: find.byType(Card)).first,
    );
    expect(card.color, SocoDarkColors.surface);
    final dropdown = _dropdown(tester, 'language');
    expect(dropdown.style!.color, SocoDarkColors.ink);
    expect(dropdown.dropdownColor, SocoDarkColors.surface);
    expect(
      (SocoDarkColors.ink.computeLuminance() + .05) /
          (SocoDarkColors.surface.computeLuminance() + .05),
      greaterThanOrEqualTo(4.5),
    );
    const storage = FlutterSecureStorage();
    expect(await storage.read(key: _auto), isNull);
    expect(api.calls, [('GET', '/api/calls/translation/languages')]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CL-08 shows the saved language when the catalog is offline', (
    tester,
  ) async {
    final api = _CallPreferencesApi(offline: true);
    await _mount(
      tester,
      api,
      const Size(320, 550),
      values: {_auto: 'false', _lang: 'fr', _captions: 'translated'},
    );
    final field = _field('language');
    final scrollable = find
        .descendant(of: _field('screen'), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(field, 100, scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(tester.widget(_field('language-pair')), isA<Column>());
    expect(_dropdown(tester, 'language').value, 'fr');
    expect(
      find.descendant(of: field, matching: find.text('Français (Pháp)')),
      findsOneWidget,
    );
    expect(tester.getSize(field).height, greaterThanOrEqualTo(48));
    expect(api.calls, [('GET', '/api/calls/translation/languages')]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CL-08 saves exact local options without starting translation', (
    tester,
  ) async {
    final api = _CallPreferencesApi();
    var backed = false;
    const storage = FlutterSecureStorage();
    await _mount(
      tester,
      api,
      const Size(390, 740),
      onBack: () => backed = true,
    );
    expect(tester.widget<SwitchListTile>(_field('auto')).value, isFalse);
    expect(tester.widget(_field('language-pair')), isA<Row>());
    expect(
      find.text('Chỉ gửi giọng nói tới AI khi từng người tham gia cho phép.'),
      findsOneWidget,
    );
    await _tap(tester, _field('language'));
    await tester.tap(find.text('Français (Pháp)').hitTestable().last);
    await tester.pumpAndSettle();
    await _tap(tester, _field('captions'));
    await tester.tap(find.text('Chỉ bản dịch').hitTestable().last);
    await tester.pumpAndSettle();
    expect(await storage.read(key: _lang), isNull);
    await _tap(tester, _field('save'));
    expect(await storage.read(key: _auto), 'false');
    expect(await storage.read(key: _lang), 'fr');
    expect(await storage.read(key: _captions), 'translated');
    expect(tester.getSize(_field('save')).height, greaterThanOrEqualTo(44));
    expect(api.calls, [('GET', '/api/calls/translation/languages')]);
    await _tap(tester, find.text('Hủy'));
    expect(backed, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (locale, title, consent, apply) in [
    (
      'en',
      'Real-time translation',
      'Voice is sent to AI only when each participant consents.',
      'Apply changes',
    ),
    ('zh', '实时翻译', '只有各位参与者同意后，才会将语音发送给 AI。', '应用更改'),
    ('ja', 'リアルタイム翻訳', '各参加者が同意した場合にのみ、音声がAIに送信されます。', '変更を適用'),
    ('ko', '실시간 번역', '참여자 각자가 동의한 경우에만 음성이 AI로 전송됩니다.', '변경 적용'),
  ]) {
    testWidgets('CL-08 localizes consent and save controls: $locale', (
      tester,
    ) async {
      final api = _CallPreferencesApi();
      const storage = FlutterSecureStorage();
      await _mount(tester, api, const Size(320, 550), locale: locale);
      expect(find.text(title), findsOneWidget);
      expect(find.text(consent), findsOneWidget);
      expect(tester.widget<SwitchListTile>(_field('auto')).value, isFalse);
      final control = find.widgetWithText(FilledButton, apply);
      final scrollable = find
          .descendant(of: _field('screen'), matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(control, 100, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(control.hitTestable(), findsOneWidget);
      expect(tester.getSize(control).height, greaterThanOrEqualTo(44));
      expect(await storage.read(key: _auto), isNull);
      expect(api.calls, [('GET', '/api/calls/translation/languages')]);
      expect(tester.takeException(), isNull);
    });
  }
}
