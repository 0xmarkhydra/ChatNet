import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/widgets.dart';

void main() {
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.5)]) {
    testWidgets(
      'FD-01 compact story tray opens the existing flow at $width px',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        dispatcher.textScaleFactorTestValue = scale;
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        addTearDown(dispatcher.clearTextScaleFactorTestValue);
        final api = DemoApi();
        final now = DateTime.now();
        // Exercise prior-year date labels regardless of the test date.
        for (final room in api.rooms) {
          room['lastMessageAt'] = DateTime(
            now.year - 2,
            10,
            15,
          ).toIso8601String();
        }
        api.stories
          ..clear()
          ..addAll([
            for (final (id, author, name, text) in [
              (30, 'miku-fixture', 'Tên tác giả rất dài', 'Tin đầu tiên'),
              (31, 'miku-fixture', 'Tên tác giả rất dài', 'Tin thứ hai'),
              (
                32,
                api.user['username'].toString(),
                'Tin của tôi',
                'Tin đã đăng',
              ),
            ])
              {
                'id': id,
                'author': author,
                'authorDisplayName': name,
                'text': text,
                'createdAt': now
                    .subtract(Duration(minutes: 60 - id))
                    .toIso8601String(),
                'expiresAt': now
                    .add(const Duration(hours: 2))
                    .toIso8601String(),
              },
          ]);
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-feed')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        final create = find.byKey(const ValueKey('story-create-card'));
        final own = find.byKey(ValueKey('story-group-${api.user['username']}'));
        final author = find.byKey(const ValueKey('story-group-miku-fixture'));
        expect(
          find.byKey(const PageStorageKey('feed-story-tray')),
          findsOneWidget,
        );
        expect(author, findsOneWidget);
        expect(
          tester.getTopLeft(own).dx,
          lessThan(tester.getTopLeft(author).dx),
        );
        if (scale == 1) {
          expect(tester.getSize(author), const Size(94, 84));
        } else {
          final header = find.byKey(const ValueKey('web-appbar'));
          final title = find.descendant(
            of: header,
            matching: find.text('Bảng tin'),
          );
          expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
          expect(
            find.byKey(const ValueKey('header-search-open')).hitTestable(),
            findsOneWidget,
          );
        }
        final avatar = find.descendant(
          of: author,
          matching: find.byType(UserAvatar),
        );
        expect(tester.getSize(avatar), const Size.square(24));
        final target = find.descendant(
          of: create,
          matching: find.byType(InkWell),
        );
        expect(tester.getSize(target).width, greaterThanOrEqualTo(44));

        if (scale == 1) {
          await tester.tap(author);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          final viewer = find.byKey(const ValueKey('feed-text-story-viewer'));
          expect(
            find.descendant(of: viewer, matching: find.text('Tin đầu tiên')),
            findsOneWidget,
          );
        } else {
          await tester.tap(create);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('story-text-choice')),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }
}
