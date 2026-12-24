import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/mobile_header_search.dart';

void main() {
  for (final (locale, menu, sender, period, countPattern) in [
    (
      'en',
      'Search messages',
      'All senders',
      'Time',
      r'^[0-9]+ matching messages$',
    ),
    ('zh', '搜索消息', '所有发送者', '时间', r'^[0-9]+ 条匹配消息$'),
    ('ja', 'メッセージを検索', 'すべての送信者', '期間', r'^一致するメッセージ：[0-9]+件$'),
    ('ko', '메시지 검색', '모든 발신자', '기간', r'^일치하는 메시지 [0-9]+개$'),
  ]) {
    testWidgets('CH-06b search filter labels follow $locale', (tester) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi()..preferences['appLocale'] = locale;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
      await tester.pumpAndSettle();
      final open = find.text(menu);
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      final senderFilter = find.byKey(
        const ValueKey('conversation-search-sender'),
      );
      final dateFilter = find.byKey(const ValueKey('conversation-search-date'));
      expect(
        find.descendant(of: senderFilter, matching: find.text(sender)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dateFilter, matching: find.text(period)),
        findsOneWidget,
      );
      expect(find.textContaining(RegExp(countPattern)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets('CH-06b compact dark input preserves search and clear targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController(text: 'Tin đã gửi');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final updates = <String>[];
    final theme = ThemeData.dark(useMaterial3: true);
    const key = ValueKey('inchat-input');
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: MobileHeaderSearchField(
            inputKey: key,
            inConversation: true,
            controller: controller,
            focusNode: focus,
            onChanged: updates.add,
          ),
        ),
      ),
    );
    final input = find.byKey(key);
    final field = tester.widget<TextField>(input);
    final border = field.decoration!.enabledBorder as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(12));
    expect(field.decoration!.fillColor, theme.colorScheme.surface);
    expect(field.style!.color, theme.colorScheme.onSurface);
    expect(tester.getSize(input).height, 44);
    final clear = find.descendant(of: input, matching: find.byType(IconButton));
    expect(tester.getSize(clear).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(clear).height, greaterThanOrEqualTo(44));
    await tester.tap(clear);
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(updates, ['']);
    expect(focus.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
