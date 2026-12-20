import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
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
}
