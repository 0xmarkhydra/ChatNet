import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';

void main() {
  test('IA-006 Chat keeps its open conversation across tab switches', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(mobileShellProvider.notifier);
    MobileShellState read() => container.read(mobileShellProvider);

    notifier.setConversationOpen(true);
    notifier.select(SocoTab.feed);
    expect(read().conversationOpen, isFalse);
    expect(read().hideBottomNavigation(compact: true), isFalse);

    notifier.select(SocoTab.profile);
    notifier.select(SocoTab.chat);
    expect(read().tab, SocoTab.chat);
    expect(read().conversationOpen, isTrue);
    expect(read().hideBottomNavigation(compact: true), isTrue);

    notifier.setConversationOpen(false);
    notifier.select(SocoTab.market);
    notifier.select(SocoTab.chat);
    expect(read().conversationOpen, isFalse);

    notifier.setConversationOpen(true);
    notifier.select(SocoTab.contacts);
    notifier.resetConversation();
    expect(read().tab, SocoTab.chat);
    expect(read().conversationOpen, isFalse);
  });

  testWidgets('IA-007 Android back returns to Chat before leaving the app', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('nav-feed'))),
    );

    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    expect(container.read(mobileShellProvider).tab, SocoTab.feed);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(container.read(mobileShellProvider).tab, SocoTab.chat);
    expect(tester.takeException(), isNull);
  });

  testWidgets('IA-001 tabs follow the spec and the market sits in Explore', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    final names = ['chat', 'contacts', 'discover', 'feed', 'profile'];
    final xs = [
      for (final name in names)
        tester.getCenter(find.byKey(ValueKey('nav-$name'))).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(find.byKey(const ValueKey('nav-market')), findsNothing);
    expect(find.byKey(const ValueKey('nav-travel')), findsNothing);
    for (final (name, label) in [
      ('contacts', 'Danh bạ'),
      ('discover', 'Khám phá'),
      ('feed', 'Bảng tin'),
    ]) {
      expect(
        tester.getSemantics(find.byKey(ValueKey('nav-$name'))).label,
        contains(label),
      );
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('nav-discover'))),
    );
    await tester.tap(find.byKey(const ValueKey('nav-discover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('explore-market')));
    await tester.pumpAndSettle();
    expect(container.read(mobileShellProvider).tab, SocoTab.market);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(mobileShellProvider).tab, SocoTab.discover);
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('Sovo labels added on 20/12 exist in $locale', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final key in [
        'nav.contactsTab',
        'nav.exploreTab',
        'explore.marketTitle',
        'explore.marketHint',
        'profile.appearanceSystem',
        'calls.ambientLimit',
        'calls.ambientReadSpeed',
      ]) {
        expect(tr(captured, key), isNot(key));
      }
    });
  }
}
