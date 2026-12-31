import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

Future<DemoApi> _open(
  WidgetTester tester,
  String locale,
  void Function(DemoApi) change,
) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = DemoApi()..preferences['appLocale'] = locale;
  api.stories.clear();
  change(api);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  return api;
}

Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

Finder _inRow(String text) => find.descendant(
  of: find.byKey(const ValueKey('rail-room-2')),
  matching: find.textContaining(text, findRichText: true),
);

void main() {
  // The wide test font overflows the date picker of the framework.
  setUpAll(() async {
    await (FontLoader('Be Vietnam Pro')
          ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf')))
        .load();
  });

  for (final (locale, photo, sticker, empty) in [
    ('vi', 'Ảnh', 'Sticker', 'Bắt đầu trò chuyện'),
    ('en', 'Photo', 'Sticker', 'Start a conversation'),
  ]) {
    for (final (raw, shown) in [
      ('[Ảnh]', photo),
      ('https://media1.giphy.com/media/a/giphy.gif', sticker),
      // The server sends no text once the latest message is recalled.
      ('', empty),
      ('Hẹn gặp nhé', 'Hẹn gặp nhé'),
    ]) {
      testWidgets('inbox shows "$raw" in $locale', (tester) async {
        await _open(tester, locale, (api) {
          api.rooms.firstWhere((room) => room['id'] == 2)['lastMessage'] = raw;
        });
        expect(_inRow(shown), findsOneWidget);
        expect(_inRow('['), findsNothing);
        await _close(tester);
      });
    }
  }

  for (final (locale, day, range) in [
    ('vi', '5/3/2026', '25 thg 11 – 30 thg 11'),
    ('en', '3/5/2026', 'Nov 25 – Nov 30'),
  ]) {
    testWidgets('chat dates follow the app language in $locale', (
      tester,
    ) async {
      await _open(tester, locale, (api) {
        api.messages[2]!.first['createdAt'] = DateTime(
          2026,
          3,
          5,
          9,
        ).toIso8601String();
      });
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text(day), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
      await tester.pumpAndSettle();
      final search = find.text(
        locale == 'vi' ? 'Tìm tin nhắn' : 'Search messages',
      );
      await tester.ensureVisible(search);
      await tester.tap(search);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final filter = find.byKey(const ValueKey('conversation-search-date'));
      await tester.tap(filter);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(DateRangePickerDialog))).pop(
        DateTimeRange(
          start: DateTime(2026, 11, 25),
          end: DateTime(2026, 11, 30),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final label = find.descendant(of: filter, matching: find.text(range));
      expect(label, findsOneWidget);
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: label, matching: find.byType(RichText)),
      );
      expect(text.didExceedMaxLines, isFalse);
      // Two lines still fit the 48 px touch target.
      expect(tester.getSize(filter).height, 48);
      await _close(tester);
    });
  }
}
