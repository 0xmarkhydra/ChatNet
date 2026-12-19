import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/call_translation_settings_screen.dart';
import 'package:soco/demo.dart';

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
}
