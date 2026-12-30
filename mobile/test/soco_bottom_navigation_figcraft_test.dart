import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';

const _bar = ValueKey('nav-capsule');
const _ball = ValueKey('nav-selection-indicator');
const _tabs = ['chat', 'contacts', 'discover', 'feed', 'profile'];

Finder _tab(String name) => find.byKey(ValueKey('nav-$name'));

void main() {
  testWidgets('Chat exposes the exact unread count', (tester) async {
    final unread = ValueNotifier(120);
    addTearDown(unread.dispose);
    var selected = SocoTab.feed;
    Future<void> show(String locale) => tester.pumpWidget(
      MaterialApp(
        home: UiTranslations(
          locale: locale,
          messages: const {},
          child: Scaffold(
            bottomNavigationBar: StatefulBuilder(
              builder: (_, setState) => ValueListenableBuilder<int>(
                valueListenable: unread,
                builder: (_, value, _) => SocoBottomNavigationBar(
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
    SemanticsData data(Finder finder) =>
        tester.getSemantics(finder).getSemanticsData();

    expect(find.text('99+'), findsOneWidget);
    expect(data(_tab('chat')).value, '120 unread messages');
    expect(data(_tab('chat')).label, 'Chat');
    expect(find.bySemanticsLabel(RegExp(r'99\+')), findsNothing);
    expect(data(_tab('chat')).hasAction(SemanticsAction.tap), isTrue);
    expect(data(_tab('feed')).value, isEmpty);

    final node = tester.getSemantics(_tab('chat'));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(selected, SocoTab.chat);

    unread.value = 1;
    await tester.pumpAndSettle();
    expect(data(_tab('chat')).value, '1 unread message');
    expect(find.text('1'), findsOneWidget);

    unread.value = 0;
    await tester.pumpAndSettle();
    expect(data(_tab('chat')).value, isEmpty);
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
      expect(data(_tab('chat')).value, value);
      expect(selected, SocoTab.chat);
    }
  });

  // Feed and Profile come from the server bundle outside Vietnamese.
  testWidgets('Every locale names the five tabs', (tester) async {
    for (final (locale, labels) in [
      ('vi', ['Chat', 'Danh bạ', 'Khám phá', 'Bảng tin', 'Cá nhân']),
      ('en', ['Chat', 'Contacts', 'Explore', null, null]),
      ('zh', ['聊天', '通讯录', '探索', null, null]),
      ('ja', ['チャット', '連絡先', '探索', null, null]),
      ('ko', ['채팅', '연락처', '탐색', null, null]),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: UiTranslations(
            locale: locale,
            messages: const {},
            child: Scaffold(
              bottomNavigationBar: SocoBottomNavigationBar(
                selected: SocoTab.chat,
                unreadTotal: 0,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      for (final (index, label) in labels.indexed) {
        if (label == null) continue;
        expect(
          find.descendant(of: _tab(_tabs[index]), matching: find.text(label)),
          findsOneWidget,
          reason: '$locale $label',
        );
      }
    }
  });

  for (final (size, brightness, accessible) in [
    (const Size(390, 844), Brightness.light, false),
    (const Size(320, 568), Brightness.dark, true),
    (const Size(390, 844), Brightness.dark, false),
  ]) {
    testWidgets(
      'Wave Nav tabs and targets on ${size.width}, ${brightness.name}, '
      'accessible=$accessible',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var selected = SocoTab.chat;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: accessible,
                highContrast: accessible,
                textScaler: TextScaler.linear(accessible ? 1.6 : 1),
              ),
              child: child!,
            ),
            home: Scaffold(
              bottomNavigationBar: StatefulBuilder(
                builder: (_, setState) => SocoBottomNavigationBar(
                  selected: selected,
                  unreadTotal: 120,
                  onSelected: (tab) => setState(() => selected = tab),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.getSize(find.byKey(_bar)), Size(size.width, 88));
        expect(
          find.byKey(_bar),
          paints..path(
            color: brightness == Brightness.dark
                ? SovoDark.surface
                : Colors.white,
          ),
        );
        expect(find.byType(InkWell), findsNWidgets(5));
        // The market lives inside Khám phá, the journey inside Cá nhân.
        expect(_tab('market'), findsNothing);
        expect(_tab('travel'), findsNothing);

        for (final name in _tabs) {
          expect(tester.getSize(_tab(name)).shortestSide, greaterThan(44));
          await tester.tap(_tab(name));
          await tester.pump();
          if (!accessible) await tester.pumpAndSettle();
          expect(selected.name, name);
          expect(tester.getSize(find.byKey(_ball)), const Size(48, 48));
          expect(
            tester.getCenter(find.byKey(_ball)).dx,
            closeTo(tester.getCenter(_tab(name)).dx, .5),
          );
          expect(
            find.byKey(const ValueKey('nav-profile-avatar')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  testWidgets('Ball sinks, resurfaces and survives an interrupted move', (
    tester,
  ) async {
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    var selected = SocoTab.chat;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: StatefulBuilder(
            builder: (_, setState) => SocoBottomNavigationBar(
              selected: selected,
              unreadTotal: 3,
              onSelected: (tab) => setState(() => selected = tab),
            ),
          ),
        ),
      ),
    );
    Offset ball() => tester.getCenter(find.byKey(_ball));
    final rest = ball();

    await tester.tap(_tab('profile'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(ball().dy, greaterThan(rest.dy + 50));

    // Going back mid-glide must not teleport the ball.
    final before = ball();
    await tester.tap(_tab('chat'));
    await tester.pump();
    expect((ball() - before).distance, lessThan(1));

    await tester.pumpAndSettle();
    expect((ball() - rest).distance, lessThan(.5));
    expect(tester.takeException(), isNull);
  });
}
