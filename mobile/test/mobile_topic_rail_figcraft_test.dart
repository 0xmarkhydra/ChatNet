import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/mobile_channel_picker.dart';

void main() {
  testWidgets('CH-01c topic rows preserve real badges and channel targets', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    final selected = <int>[];
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    const name = 'Một chủ đề dài cần thu gọn trong khung bên cạnh';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 248,
            child: MobileChannelPicker(
              group: const {'id': 1, 'unreadCount': 87},
              channels: const [
                {
                  'id': 7,
                  'name': name,
                  'lastMessage': 'Bản vẽ mới nhất',
                  'lastMessageSender': 'Maya',
                  'unreadCount': 12,
                },
                {'id': 9, 'name': 'Kỹ thuật', 'unreadCount': 0},
              ],
              searchController: search,
              loading: false,
              selectedId: 7,
              onSearchChanged: () {},
              onSelect: selected.add,
            ),
          ),
        ),
      ),
    );
    Finder row(int id) => find.byKey(ValueKey('mobile-channel-$id'));
    Finder badge(int id) => find.byKey(ValueKey('mobile-topic-unread-$id'));
    expect(tester.getSize(row(7)).height, greaterThanOrEqualTo(59));
    expect(tester.getSize(badge(7)).height, greaterThanOrEqualTo(18));
    expect(
      find.descendant(of: badge(7), matching: find.text('12')),
      findsOneWidget,
    );
    expect(badge(0), findsNothing);
    expect(badge(9), findsNothing);
    expect(find.text('87'), findsNothing);
    expect(
      tester.widget<Text>(find.text(name)).overflow,
      TextOverflow.ellipsis,
    );
    expect(
      find.descendant(of: row(7), matching: find.text('Maya: Bản vẽ mới nhất')),
      findsOneWidget,
    );
    await tester.tap(row(7));
    await tester.tap(row(0));
    expect(selected, [7, 0]);
    expect(tester.takeException(), isNull);
  });
}
