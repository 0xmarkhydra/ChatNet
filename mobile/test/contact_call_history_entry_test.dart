import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/contact_friend_profile_sheet.dart';

Future<void> _pump(WidgetTester tester, {VoidCallback? onCallHistory}) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContactFriendProfileSheet(
              person: {'username': 'maya', 'displayName': 'Maya Chen'},
              metadata: const {},
              api: DemoApi(),
              onMessage: () {},
              onViewProfile: () {},
              onUpdateMetadata: (_) async {},
              onUnfriend: () async {},
              onBlock: () async {},
              onReport: () async {},
              onCallHistory: onCallHistory,
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('PL-02 contact profile opens call history from a 52px row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opened = 0;
    await _pump(tester, onCallHistory: () => opened++);
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('contact-call-history'));
    expect(row, findsOneWidget);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(52));
    // The same entry is also offered among the profile options.
    expect(find.text('Lịch sử cuộc gọi'), findsNWidgets(2));
    await tester.tap(row);
    expect(opened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PL-02 the entry is hidden when no handler is given', (
    tester,
  ) async {
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contact-call-history')), findsNothing);
  });

  testWidgets('DS-16 profile close and option buttons are 44px tall', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester, onCallHistory: () {});
    await tester.pumpAndSettle();
    final close = find.widgetWithIcon(IconButton, LucideIcons.x);
    expect(tester.getSize(close).shortestSide, greaterThanOrEqualTo(44));
    for (final label in ['Đặt biệt danh', 'Báo cáo', 'Ghi chú riêng']) {
      final option = find.widgetWithText(TextButton, label);
      expect(tester.getSize(option).height, greaterThanOrEqualTo(44));
    }
  });
}
