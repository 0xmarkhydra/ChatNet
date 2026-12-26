import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/interpretation/data/interpretation_languages.dart';
import 'package:soco/features/interpretation/presentation/interpretation_screen.dart';
import 'package:soco/localization.dart';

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

/// Scrolls the tools sheet until the row is on screen.
Future<Finder> _findTool(WidgetTester tester, String key) async {
  final item = find.byKey(ValueKey(key));
  await tester.scrollUntilVisible(
    item,
    80,
    scrollable: find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  return item;
}

/// Explore keeps its extra actions in one sheet beside the microphone.
Future<void> _openTool(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(const ValueKey('interpretation-tools')));
  await tester.pumpAndSettle();
  final item = await _findTool(tester, key);
  expect(item.hitTestable(), findsOneWidget);
  await tester.tap(item);
  await tester.pumpAndSettle();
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

  await _openTool(tester, 'interpretation-tool-history');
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
  // Interpreter preferences persist on the device; start each case clean.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'DM-09 swap and transcript indicators use a readable OLED accent',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _NoInterpretationNetwork();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
        ),
      );
      await tester.pumpAndSettle();
      final swap = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == 'Đổi ngôn ngữ',
        ),
      );
      expect(
        swap.style?.foregroundColor?.resolve({}),
        SocoDarkColors.accentText,
      );
      final emptyIcon = tester.widget<AppIcon>(
        find.byKey(const ValueKey('interpretation-transcript-empty-icon')),
      );
      expect(emptyIcon.color, SocoDarkColors.accentText);
      final fg = SocoDarkColors.accentText.computeLuminance();
      final bg = SocoDarkColors.surface.computeLuminance();
      expect(fg + .05, greaterThanOrEqualTo(4.5 * (bg + .05)));
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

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
      final empty = find.text('Bản dịch sẽ xuất hiện tại đây khi có lời nói.');
      final scroll = find.byKey(const ValueKey('interpretation-mobile-scroll'));
      expect(mic, findsOneWidget);
      await tester.scrollUntilVisible(
        empty,
        120,
        scrollable: find
            .descendant(of: scroll, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(empty, findsOneWidget);
      expect(tester.getRect(mic).bottom, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
      // Same column as the live modal; wide screens centre it like the dialog.
      expect(tester.getSize(scroll).width, lessThanOrEqualTo(720));
      final micBefore = tester.getCenter(mic);
      await tester.ensureVisible(empty);
      await tester.pumpAndSettle();
      final emptyRect = tester.getRect(empty);
      final scrollRect = tester.getRect(scroll);
      expect(emptyRect.top, greaterThanOrEqualTo(scrollRect.top - 1));
      expect(emptyRect.bottom, lessThanOrEqualTo(scrollRect.bottom + 1));
      expect(tester.getCenter(mic), micBefore);
      expect(tester.getCenter(mic).dy, greaterThan(emptyRect.bottom));
      // Short screens scroll the mode chips with the log, as in the modal.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('interpretation-mode-conversation')),
        -120,
        scrollable: find
            .descendant(of: scroll, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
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
      // The chips scroll out of view with the log, as in the modal.
      final mode = find.byKey(
        const ValueKey('interpretation-mode-auto'),
        skipOffstage: false,
      );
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
      await _openTool(tester, 'interpretation-tool-fullscreen');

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

      expect(find.byTooltip('Công cụ phiên dịch'), findsOneWidget);
      await _openTool(tester, 'interpretation-tool-face');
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

    await tester.tap(find.byTooltip('Công cụ phiên dịch'));
    await tester.pumpAndSettle();
    final entry = await _findTool(tester, 'interpretation-privacy');
    expect(
      find.descendant(of: entry, matching: find.text('Minh bạch về dữ liệu')),
      findsOneWidget,
    );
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

  testWidgets('AI-09 history timestamps follow the UI language', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final time = DateTime(2026, 3, 14, 16, 7, 9).millisecondsSinceEpoch;
    const expected = {
      'vi': '14/03/2026 16:07:09',
      'en': '03/14/2026 16:07:09',
      'zh': '2026/03/14 16:07:09',
      'ja': '2026/03/14 16:07:09',
      'ko': '2026. 03. 14. 16:07:09',
      'de': '14.3.2026 16:07:09',
    };
    for (final entry in expected.entries) {
      final api = _NoInterpretationNetwork();
      FlutterSecureStorage.setMockInitialValues({
        'chatnet.interpretation.history.${api.user['id']}': jsonEncode([
          {'time': time, 'segments': const []},
        ]),
      });
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {'calls.historyShort': 'Fixture history'},
          child: MaterialApp(
            key: ValueKey(entry.key),
            locale: Locale(entry.key),
            supportedLocales: [Locale(entry.key)],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(body: InterpretationScreen(api: api, visible: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scope = tester.element(find.byType(InterpretationScreen));
      await tester.tap(find.byKey(const ValueKey('interpretation-tools')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('interpretation-tool-history')),
          matching: find.text(tr(scope, 'calls.historyShort')),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('interpretation-tool-history')),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(
        find.byTooltip('${tr(scope, 'common.clear')} · ${entry.value}'),
        findsOneWidget,
      );
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      api.dispose();
    }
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

      await _openTool(tester, 'interpretation-tool-history');

      String stamp(int time) {
        final local = DateTime.fromMillisecondsSinceEpoch(time);
        String two(int value) => value.toString().padLeft(2, '0');
        return '${two(local.day)}/${two(local.month)}/${local.year} '
            '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
      }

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
