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
    expect(saved, {
      'mode': 'conversation',
      'source': 'ko',
      'target': 'ja',
      'readSpeeds': <String, dynamic>{},
    });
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

  test('AI-011 read speed cycles and maps to the TTS rate', () {
    expect(nextInterpretationReadSpeed(1), 1.25);
    expect(nextInterpretationReadSpeed(1.25), 0.75);
    expect(nextInterpretationReadSpeed(0.75), 1);
    expect(nextInterpretationReadSpeed(3), 0.75);
    expect(interpretationTtsRate(1), 0.5);
    expect(interpretationTtsRate(1.25), 0.625);
    expect(interpretationReadSpeedLabel(1), '1×');
    expect(interpretationReadSpeedLabel(0.75), '0.75×');
  });

  testWidgets('AI-011 a saved read speed is restored and kept', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _NoNetwork();
    final key = 'chatnet.interpretation.prefs.${api.user['id']}';
    FlutterSecureStorage.setMockInitialValues({
      key: jsonEncode({
        'mode': 'conversation',
        'source': 'ja',
        'target': 'ko',
        'readSpeed': 1.25,
      }),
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
    // A legacy single speed migrates to the restored pair, which a swap keeps.
    expect(saved['readSpeeds'], {'ja|ko': 1.25});
    expect(tester.takeException(), isNull);
  });

  test('UP-04 read speeds are keyed by the unordered language pair', () {
    expect(
      interpretationPairKey('ja', 'vi'),
      interpretationPairKey('vi', 'ja'),
    );
    expect(interpretationPairKey('en-US', 'vi'), 'en|vi');
  });

  testWidgets('UP-04 each language pair keeps its own read speed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _NoNetwork();
    final key = 'chatnet.interpretation.prefs.${api.user['id']}';
    FlutterSecureStorage.setMockInitialValues({
      key: jsonEncode({
        'mode': 'conversation',
        'source': 'ja',
        'target': 'vi',
        'readSpeeds': {'ja|vi': 0.75, 'en|vi': 1.25},
      }),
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
    expect(saved['source'], 'vi');
    expect(saved['readSpeeds'], {'ja|vi': 0.75, 'en|vi': 1.25});
    expect(tester.takeException(), isNull);
  });
}
