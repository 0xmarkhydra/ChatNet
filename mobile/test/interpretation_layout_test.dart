import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/features/interpretation/data/interpretation_languages.dart';
import 'package:soco/features/interpretation/presentation/interpretation_screen.dart';

class _NoInterpretationNetwork extends DemoApi {
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add('$method $path');
    throw StateError(
      'The large-text fixture must not use a translation service',
    );
  }
}

Future<_NoInterpretationNetwork> _mountSavedInterpretation(
  WidgetTester tester,
  List<Map<String, Object>> segments,
) async {
  final api = _NoInterpretationNetwork();
  FlutterSecureStorage.setMockInitialValues({
    'chatnet.interpretation.history.${api.user['id']}': jsonEncode([
      {'time': 1700000000000, 'segments': segments},
    ]),
  });
  addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
    ),
  );
  await tester.pumpAndSettle();

  final scroll = find.byKey(const ValueKey('interpretation-mobile-scroll'));
  final history = find.byTooltip('Lịch sử');
  await tester.scrollUntilVisible(
    history,
    120,
    scrollable: find
        .descendant(of: scroll, matching: find.byType(Scrollable))
        .first,
  );
  await tester.tap(history);
  await tester.pumpAndSettle();
  final historyDialog = find.byType(AlertDialog);
  final record = find.descendant(
    of: historyDialog,
    matching: find.byType(ListTile),
  );
  await tester.scrollUntilVisible(
    record,
    150,
    scrollable: find.descendant(
      of: historyDialog,
      matching: find.byType(Scrollable),
    ),
  );
  await tester.ensureVisible(record);
  await tester.pumpAndSettle();
  expect(record.hitTestable(), findsOneWidget);
  await tester.tap(record);
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('drag, switch tabs and resize before tapping the interpreter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    Finder key(String value) => find.byKey(ValueKey(value));
    final shortcut = key('global-interpretation-shortcut');
    final start = tester.getCenter(shortcut);
    const nudge = Offset(-10, -2);
    await tester.drag(shortcut, nudge);
    await tester.pumpAndSettle();
    expect(tester.getCenter(shortcut), start + nudge);
    expect(key('live-microphone'), findsNothing);
    const delta = Offset(-137, -212);
    await tester.drag(shortcut, delta);
    await tester.pumpAndSettle();
    expect(tester.getCenter(shortcut), start + nudge + delta);
    expect(key('live-microphone'), findsNothing);
    await tester.tap(key('nav-contacts'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(shortcut), start + nudge + delta);
    await tester.drag(shortcut, const Offset(-900, -900));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(shortcut).dx, 12);
    expect(tester.getTopLeft(shortcut).dy, greaterThanOrEqualTo(52));
    await tester.drag(shortcut, const Offset(900, 900));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(640, 320);
    tester.view.padding = const FakeViewPadding(
      left: 32,
      right: 32,
      bottom: 12,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(shortcut).dy,
      lessThan(tester.getTopLeft(key('bottom-navigation')).dy),
    );
    expect(tester.getTopLeft(shortcut).dx, greaterThanOrEqualTo(32));
    tester.view.resetPadding();
    tester.view.physicalSize = const Size(320, 600);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(shortcut).dx, lessThanOrEqualTo(308));
    expect(
      tester.getBottomRight(shortcut).dy,
      lessThan(tester.getTopLeft(key('bottom-navigation')).dy),
    );
    expect(key('live-microphone'), findsNothing);
    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(key('live-microphone'), findsOneWidget);
    expect(find.text('Bắt đầu phiên dịch'), findsOneWidget);
    expect(find.text('Dừng nghe'), findsNothing);
    expect(find.byTooltip('Âm thanh bản dịch'), findsOneWidget);
    expect(find.byIcon(LucideIcons.settings), findsNothing);
    await tester.tap(key('live-audio'));
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.volumeX), findsOneWidget);
    await tester.tap(key('live-language-swap'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: key('interpretation-language-source'),
        matching: find.text('Tiếng Việt'),
      ),
      findsOneWidget,
    );
    await tester.tap(key('live-close'));
    await tester.pumpAndSettle();
    expect(key('live-microphone'), findsNothing);
    expect(key('contacts-tab-0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live language preference and controls fit a short landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InterpretationScreen(
            api: DemoApi(),
            visible: true,
            liveTarget: 'en',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('interpretation-language-target')),
        matching: find.text('English'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('live-microphone')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 490),
    const Size(360, 640),
    const Size(390, 680),
    const Size(1280, 800),
  ]) {
    testWidgets('interpreter layout at ${size.width} x ${size.height}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InterpretationScreen(api: DemoApi(), visible: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mic = find.text('Bắt đầu phiên dịch');
      final transcript = find.text('Nội dung phiên dịch');
      expect(mic, findsOneWidget);
      expect(transcript, findsOneWidget);
      expect(tester.getRect(mic).bottom, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
      if (size.width >= 760) {
        expect(
          tester.getCenter(mic).dx,
          lessThan(tester.getCenter(transcript).dx),
        );
      } else {
        final micBefore = tester.getCenter(mic);
        final scroll = find.byKey(
          const ValueKey('interpretation-mobile-scroll'),
        );
        await tester.ensureVisible(transcript);
        await tester.pumpAndSettle();
        final transcriptRect = tester.getRect(transcript);
        final scrollRect = tester.getRect(scroll);
        expect(transcriptRect.top, greaterThanOrEqualTo(scrollRect.top - 1));
        expect(transcriptRect.bottom, lessThanOrEqualTo(scrollRect.bottom + 1));
        expect(tester.getCenter(mic), micBefore);
        expect(tester.getCenter(mic).dy, greaterThan(transcriptRect.bottom));
        await tester.ensureVisible(
          find.byKey(const ValueKey('interpretation-mode-conversation')),
        );
        await tester.pumpAndSettle();
      }
      await tester.tap(
        find.byKey(const ValueKey('interpretation-mode-conversation')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('language picker searches and swaps the selected pair', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InterpretationScreen(api: DemoApi(), visible: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final source = find.byKey(const ValueKey('interpretation-language-source'));
    final target = find.byKey(const ValueKey('interpretation-language-target'));
    await tester.tap(source);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('interpretation-language-search'));
    expect(search, findsOneWidget);
    expect(find.text('🇺🇸'), findsWidgets);
    expect(interpretationLiveCodes.length, 78);
    expect(interpretationTextCodes.length, 184);
    await tester.enterText(search, 'tieng viet');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('interpretation-language-option-en')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey('interpretation-language-option-vi')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: source, matching: find.text('Tiếng Việt')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: target, matching: find.text('English')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'listen can choose text-only language and mode switch restores valid pair',
    (tester) async {
      tester.view.physicalSize = const Size(390, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InterpretationScreen(api: DemoApi(), visible: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final target = find.byKey(
        const ValueKey('interpretation-language-target'),
      );
      await tester.tap(
        find.byKey(const ValueKey('interpretation-mode-listen')),
      );
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('interpretation-language-search')),
        'Esperanto',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('interpretation-language-option-eo')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: target,
          matching: find.text(interpretationLanguages['eo']!.$2),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('interpretation-mode-auto')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: target, matching: find.text('Tiếng Việt')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'short mobile screen scrolls settings and keeps microphone fixed',
    (tester) async {
      tester.view.physicalSize = const Size(320, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InterpretationScreen(api: DemoApi(), visible: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = find.byKey(const ValueKey('interpretation-mobile-scroll'));
      final mic = find.text('Bắt đầu phiên dịch');
      final before = tester.getCenter(mic);
      final mode = find.byKey(const ValueKey('interpretation-mode-auto'));
      final top = tester.getTopLeft(mode).dy;
      await tester.drag(scroll, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(mode).dy, lessThan(top));
      expect(tester.getCenter(mic), before);
      await tester.drag(scroll, const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(mode).dy, closeTo(top, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Large-text interpretation keeps the translation, source and close visible',
    (tester) async {
      tester.view.physicalSize = const Size(320, 490);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.reset);
      final dispatch = tester.binding.platformDispatcher;
      dispatch.textScaleFactorTestValue = 1.8;
      addTearDown(dispatch.clearTextScaleFactorTestValue);
      const original = 'The museum opens at nine. The entrance is on the left.';
      const translation = 'Bảo tàng mở cửa lúc chín giờ. Lối vào ở bên trái.';
      final api = await _mountSavedInterpretation(tester, [
        {
          'original': original,
          'translation': translation,
          'source': 'en',
          'target': 'vi',
          'self': true,
        },
      ]);
      final fullscreen = find.byTooltip('Toàn màn hình');
      await tester.ensureVisible(fullscreen);
      await tester.tap(fullscreen);
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      expect(
        find.descendant(of: dialog, matching: find.text('Chữ lớn')),
        findsOneWidget,
      );
      final translatedText = find.descendant(
        of: dialog,
        matching: find.text(translation),
      );
      expect(translatedText, findsOneWidget);
      expect(
        tester.widget<Text>(translatedText).style?.fontSize,
        greaterThanOrEqualTo(26),
      );
      expect(
        find.descendant(of: dialog, matching: find.text(original)),
        findsOneWidget,
      );
      final close = find.descendant(
        of: dialog,
        matching: find.byTooltip('Đóng'),
      );
      expect(close.hitTestable(), findsOneWidget);
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      expect(tester.getTopLeft(close).dy, greaterThanOrEqualTo(24));
      expect(tester.takeException(), isNull);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (size, scale) in [
    (const Size(390, 844), 1.6),
    (const Size(320, 490), 1.8),
  ]) {
    testWidgets('Face-to-face keeps both sides at ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
      addTearDown(tester.view.reset);
      final dispatch = tester.binding.platformDispatcher;
      dispatch.textScaleFactorTestValue = scale;
      addTearDown(dispatch.clearTextScaleFactorTestValue);

      const selfOriginal = 'Where is the museum entrance?';
      const selfTranslation = 'Lối vào bảo tàng ở đâu?';
      const otherOriginal = 'Cửa chính ở bên trái.';
      const otherTranslation = 'The main entrance is on the left.';
      final api = await _mountSavedInterpretation(tester, [
        {
          'original': selfOriginal,
          'translation': selfTranslation,
          'source': 'en',
          'target': 'vi',
          'self': true,
        },
        {
          'original': otherOriginal,
          'translation': otherTranslation,
          'source': 'vi',
          'target': 'en',
          'self': false,
        },
      ]);

      final face = find.byTooltip('Đối mặt');
      await tester.ensureVisible(face);
      expect(face.hitTestable(), findsOneWidget);
      await tester.tap(face);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      Finder inDialog(String label) =>
          find.descendant(of: dialog, matching: find.text(label));
      Finder section(String translation, String original, String heading) {
        final panel = find.ancestor(
          of: inDialog(translation),
          matching: find.byType(RotatedBox),
        );
        expect(panel, findsOneWidget);
        for (final label in [original, heading]) {
          expect(
            find.descendant(of: panel, matching: find.text(label)),
            findsOneWidget,
          );
        }
        return panel;
      }

      expect(inDialog('Đối mặt · EN ↔ VI'), findsOneWidget);
      expect(
        tester
            .widget<RotatedBox>(
              section(selfTranslation, selfOriginal, 'Đối phương · Tiếng Việt'),
            )
            .quarterTurns,
        2,
      );
      expect(
        tester
            .widget<RotatedBox>(
              section(otherTranslation, otherOriginal, 'Bạn · English'),
            )
            .quarterTurns,
        0,
      );
      final close = find.descendant(
        of: dialog,
        matching: find.byTooltip('Đóng'),
      );
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('AI-03 reports idle state and fits talk controls at 180%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 490);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.reset);
    final dispatch = tester.binding.platformDispatcher;
    dispatch.textScaleFactorTestValue = 1.8;
    addTearDown(dispatch.clearTextScaleFactorTestValue);
    final api = _NoInterpretationNetwork();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
      ),
    );
    await tester.pumpAndSettle();

    final status = find.byKey(const ValueKey('interpretation-status-live'));
    final statusWidget = tester.widget<Semantics>(status);
    expect(statusWidget.container, isTrue);
    expect(statusWidget.properties.liveRegion, isTrue);
    expect(
      find.descendant(of: status, matching: find.text('Sẵn sàng phiên dịch')),
      findsOneWidget,
    );
    final start = find.widgetWithText(FilledButton, 'Bắt đầu phiên dịch');
    expect(start.hitTestable(), findsOneWidget);
    expect(tester.getSize(start).height, greaterThanOrEqualTo(44));

    final conversation = find.byKey(
      const ValueKey('interpretation-mode-conversation'),
    );
    await Scrollable.ensureVisible(
      tester.element(conversation),
      alignment: 0.35,
    );
    await tester.pumpAndSettle();
    expect(conversation.hitTestable(), findsOneWidget);
    await tester.tap(conversation);
    await tester.pumpAndSettle();
    final self = find.widgetWithText(FilledButton, 'Bạn');
    final other = find.widgetWithText(OutlinedButton, 'Đối phương');
    for (final button in [self, other]) {
      expect(button.hitTestable(), findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
    }
    expect(find.text('Dừng nghe'), findsNothing);
    expect(api.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI-10 privacy disclosure is readable and closable at 180%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 490);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
    addTearDown(tester.view.reset);
    final dispatch = tester.binding.platformDispatcher;
    dispatch.textScaleFactorTestValue = 1.8;
    addTearDown(dispatch.clearTextScaleFactorTestValue);
    final api = _NoInterpretationNetwork();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
      ),
    );
    await tester.pumpAndSettle();

    final body = find.byKey(const ValueKey('interpretation-mobile-scroll'));
    final entry = find.widgetWithText(TextButton, 'Minh bạch về dữ liệu');
    await tester.scrollUntilVisible(
      entry,
      150,
      scrollable: find
          .descendant(of: body, matching: find.byType(Scrollable))
          .first,
    );
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(entry.hitTestable(), findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(tester.widget<AlertDialog>(dialog).scrollable, isTrue);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('nhà cung cấp'),
      ),
      findsOneWidget,
    );
    final local = find.descendant(
      of: dialog,
      matching: find.textContaining('Chỉ lưu văn bản trên thiết bị này'),
    );
    await tester.scrollUntilVisible(
      local,
      130,
      scrollable: find.descendant(
        of: dialog,
        matching: find.byType(Scrollable),
      ),
    );
    expect(local, findsOneWidget);
    final close = find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Đóng'),
    );
    expect(close.hitTestable(), findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(api.requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'AI-09 local history delete identifies and removes only one entry',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _NoInterpretationNetwork();
      final key = 'chatnet.interpretation.history.${api.user['id']}';
      const older = 1700000000000;
      const newer = 1700000600000;
      FlutterSecureStorage.setMockInitialValues({
        key: jsonEncode([
          {'time': newer, 'segments': const []},
          {'time': older, 'segments': const []},
        ]),
      });
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
        ),
      );
      await tester.pumpAndSettle();

      final history = find.byTooltip('Lịch sử');
      final scroll = find.byKey(const ValueKey('interpretation-mobile-scroll'));
      await tester.scrollUntilVisible(
        history,
        130,
        scrollable: find
            .descendant(of: scroll, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(tester.element(history), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(history.hitTestable());
      await tester.pumpAndSettle();

      String stamp(int time) => DateTime.fromMillisecondsSinceEpoch(
        time,
      ).toLocal().toString().split('.').first;
      final removeOlder = find.byTooltip('Xóa · ${stamp(older)}');
      final removeNewer = find.byTooltip('Xóa · ${stamp(newer)}');
      expect(removeOlder.hitTestable(), findsOneWidget);
      expect(removeNewer, findsOneWidget);
      await tester.tap(removeOlder);
      await tester.pumpAndSettle();

      expect(removeOlder, findsNothing);
      expect(removeNewer, findsOneWidget);
      final saved = jsonDecode((await api.storage.read(key: key))!) as List;
      expect(saved.map((entry) => (entry as Map)['time']), [newer]);
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
