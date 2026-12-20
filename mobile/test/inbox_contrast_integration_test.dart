import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';

import 'support/rendered_contrast.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'CH-01l text and unread counts are legible at 320px (dark=$dark)',
      (tester) async {
        final previous = darkModeNotifier.value;
        FlutterSecureStorage.setMockInitialValues({
          'soco.theme.dark': dark ? '1' : '0',
        });
        addTearDown(() {
          darkModeNotifier.value = previous;
          FlutterSecureStorage.setMockInitialValues({});
        });
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        final api = DemoApi()..stories.clear();
        api.rooms.firstWhere((r) => r['id'] == 2)['unreadCount'] = 7;
        api.rooms.firstWhere((r) => r['id'] == 3)
          ..['unreadCount'] = 8
          ..['muted'] = true;
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final row = find.byKey(const ValueKey('rail-room-2'));
        final matches = find.ancestor(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is ColorFiltered && w.colorFilter == darkModeFilter,
          ),
        );
        expect(matches, dark ? findsOneWidget : findsNothing);
        final filter = dark
            ? tester.widget<ColorFiltered>(matches).colorFilter
            : null;
        final background = tester
            .widget<Material>(
              find
                  .ancestor(
                    of: row,
                    matching: find.byWidgetPredicate(
                      (w) => w is Material && w.color != null,
                    ),
                  )
                  .first,
            )
            .color!;

        final ratios = <String, double>{};
        Future<void> readable(Color ink, Color paper, String label) async {
          final ratio = await tester.runAsync(
            () => renderedContrast(ink, paper, filter),
          );
          ratios[label] = ratio!;
        }

        final title = find.descendant(
          of: row,
          matching: find.text('Linh Nguyễn'),
        );
        expect(title, findsOneWidget);
        await readable(
          tester.widget<Text>(title).style!.color!,
          background,
          'room name',
        );
        final preview = tester.widget<Text>(
          find.byKey(const ValueKey('rail-preview-2')),
        );
        expect(preview.textSpan!.toPlainText(), contains('bảng màu mới'));
        await readable(
          preview.textSpan!.style!.color!,
          background,
          'message preview',
        );

        Future<void> checkBadges(String layout) async {
          for (final (id, count) in [(2, '7'), (3, '8')]) {
            final badge = find.byKey(ValueKey('rail-unread-$id'));
            final value = find.descendant(
              of: badge,
              matching: find.text(count),
            );
            expect(value, findsOneWidget);
            final fill =
                tester.widget<Container>(badge).decoration! as BoxDecoration;
            await readable(
              tester.widget<Text>(value).style!.color!,
              fill.color!,
              '$layout badge $id',
            );
          }
        }

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('rail-room-3')),
            matching: find.byIcon(LucideIcons.bellOff),
          ),
          findsOneWidget,
        );
        await checkBadges('list');
        await tester.tap(find.byKey(const ValueKey('rail-room-1')));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mobile-channel-0')), findsOneWidget);
        await checkBadges('compact');
        expect(
          ratios.entries.where((entry) => entry.value < 4.5),
          isEmpty,
          reason: 'Inbox foreground/background pairs (dark=$dark)',
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('topic-group-back')));
        await tester.pumpAndSettle();
        await tester.tap(row.hitTestable());
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('conversation-header')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }

  testWidgets('topic header grows for large text on the compact rail', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearTextScaleFactorTestValue);
    final api = DemoApi()..stories.clear();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-1')).hitTestable());
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('topic-group-header'));
    final plain = tester.getSize(header).height;
    expect(plain, greaterThanOrEqualTo(55));
    platform.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, greaterThan(plain));
    expect(
      find.byKey(const ValueKey('topic-group-back')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}
