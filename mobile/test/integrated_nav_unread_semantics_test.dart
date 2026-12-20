import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';

void main() {
  for (final compact in [false, true]) {
    testWidgets('Chat exposes the exact unread count (compact: $compact)', (
      tester,
    ) async {
      final unread = ValueNotifier(120);
      addTearDown(unread.dispose);
      var selected = SocoTab.feed;
      Future<void> show(String locale) => tester.pumpWidget(
        MaterialApp(
          home: UiTranslations(
            locale: locale,
            messages: const {'nav.chat': 'Messages'},
            child: Scaffold(
              bottomNavigationBar: StatefulBuilder(
                builder: (_, setState) => ValueListenableBuilder<int>(
                  valueListenable: unread,
                  builder: (_, value, _) => SocoBottomNavigationBar(
                    compact: compact,
                    selected: selected,
                    unreadTotal: value,
                    onSelected: (tab) => setState(() => selected = tab),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await show('en');
      await tester.pumpAndSettle();
      final chat = find.byKey(const ValueKey('nav-chat'));
      final feed = find.byKey(const ValueKey('nav-feed'));
      SemanticsData data(Finder finder) =>
          tester.getSemantics(finder).getSemanticsData();

      expect(find.text('99+'), findsOneWidget);
      expect(data(chat).value, '120 unread messages');
      expect(data(chat).label, 'Messages');
      expect(find.bySemanticsLabel(RegExp(r'99\+')), findsNothing);
      expect(data(chat).hasAction(SemanticsAction.tap), isTrue);
      expect(data(feed).value, isEmpty);

      final node = tester.getSemantics(chat);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(selected, SocoTab.chat);

      unread.value = 1;
      await tester.pumpAndSettle();
      expect(data(chat).value, '1 unread message');
      expect(find.text('1'), findsOneWidget);

      unread.value = 0;
      await tester.pumpAndSettle();
      expect(data(chat).value, isEmpty);
      expect(data(chat).label, 'Messages');
      expect(find.text('0'), findsNothing);

      unread.value = 120;
      for (final (locale, value) in [
        ('vi', '120 tin nhắn chưa đọc'),
        ('zh', '120 条未读消息'),
        ('ja', '未読メッセージ120件'),
        ('ko', '읽지 않은 메시지 120개'),
      ]) {
        await show(locale);
        await tester.pumpAndSettle();
        expect(data(chat).value, value);
        expect(selected, SocoTab.chat);
      }
    });
  }
}
