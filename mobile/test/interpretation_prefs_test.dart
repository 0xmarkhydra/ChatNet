import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/interpretation/presentation/interpretation_screen.dart';

class _NoNetwork extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async =>
      throw StateError('Preferences must stay on the device');
}

void main() {
  testWidgets('AI-003 interpreter restores and saves the language pair', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _NoNetwork();
    final key = 'chatnet.interpretation.prefs.${api.user['id']}';
    FlutterSecureStorage.setMockInitialValues({
      key: jsonEncode({'mode': 'conversation', 'source': 'ja', 'target': 'ko'}),
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
      ),
    );
    await tester.pumpAndSettle();

    final swap = find.byTooltip('Đổi ngôn ngữ');
    await tester.ensureVisible(swap.first);
    await tester.pumpAndSettle();
    await tester.tap(swap.first);
    await tester.pumpAndSettle();

    final saved = jsonDecode((await api.storage.read(key: key))!) as Map;
    expect(saved, {'mode': 'conversation', 'source': 'ko', 'target': 'ja'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI-003 malformed saved preferences keep the defaults', (
    tester,
  ) async {
    final api = _NoNetwork();
    final key = 'chatnet.interpretation.prefs.${api.user['id']}';
    FlutterSecureStorage.setMockInitialValues({key: '{"mode":"bogus"}'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(await api.storage.read(key: key), '{"mode":"bogus"}');
    expect(tester.takeException(), isNull);
  });
}
