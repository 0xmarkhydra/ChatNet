import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('MSG-005 a translated message toggles the original in place', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-contacts')));
    await tester.pumpAndSettle();
    final friend = find.byKey(const ValueKey('friend-row-2'));
    for (var step = 0; step < 12; step++) {
      if (friend.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(friend);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nhắn tin'));
    await tester.pumpAndSettle();

    final translated = find.textContaining('Bản dịch minh họa.');
    expect(translated, findsOneWidget);
    final showOriginal = find.widgetWithText(TextButton, 'Xem bản gốc');
    expect(showOriginal.hitTestable(), findsOneWidget);
    // UP-02: 44px touch height around a 28px visual pill.
    expect(tester.getSize(showOriginal).height, greaterThanOrEqualTo(44));
    final pill = find.descendant(
      of: showOriginal,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith(
              'chat-translation-pill-',
            ),
      ),
    );
    expect(tester.getSize(pill).height, 28);
    await tester.tap(showOriginal);
    await tester.pumpAndSettle();
    expect(find.text('Mình vừa cập nhật bảng màu mới.'), findsOneWidget);
    expect(translated, findsNothing);

    await tester.tap(find.widgetWithText(TextButton, 'Xem bản dịch'));
    await tester.pumpAndSettle();
    expect(translated, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
