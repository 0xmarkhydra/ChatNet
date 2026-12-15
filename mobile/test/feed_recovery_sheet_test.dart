import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/data/feed_create_queue.dart';
import 'package:soco/features/feed/presentation/widgets/feed_recovery_sheet.dart';

const key = 'intent_aaaaaaaaaaaaaaaaaaaa';
const now = 100000;

FeedCreateIntent intent({
  int attempts = 0,
  int retryAt = 0,
  bool review = false,
}) => FeedCreateIntent(
  key: key,
  path: '/api/posts',
  body: '{"content":"private draft content"}',
  createdAt: now,
  attempts: attempts,
  nextAttemptAt: retryAt,
  requiresReview: review,
);

Future<void> mount(WidgetTester tester, FeedRecoveryAccess access) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: FeedRecoverySheet(access: access, now: () => now),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'read-only launch shows status without exposing body or sending',
    (tester) async {
      var sends = 0;
      await mount(
        tester,
        FeedRecoveryAccess(
          isCurrent: () => true,
          read: () async => [intent(attempts: 1)],
          discard: (_) async {
            sends++;
          },
        ),
      );
      expect(find.text('Chưa xác nhận'), findsOneWidget);
      expect(find.textContaining('private draft content'), findsNothing);
      expect(
        find.byKey(const ValueKey('feed-recovery-retry-$key')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('feed-recovery-discard-$key')),
        findsNothing,
      );
      expect(sends, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('retry is explicit and double submission is disabled', (
    tester,
  ) async {
    var sends = 0;
    var rows = [intent(attempts: 1)];
    final pending = Completer<void>();
    await mount(
      tester,
      FeedRecoveryAccess(
        isCurrent: () => true,
        read: () async => rows,
        discard: (_) async {},
        recover: (id) async {
          expect(id, key);
          sends++;
          await pending.future;
          rows = [];
        },
      ),
    );
    expect(sends, 0);
    final retry = find.byKey(const ValueKey('feed-recovery-retry-$key'));
    await tester.tap(retry);
    await tester.pump();
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNull);
    expect(sends, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Đã xác nhận và đồng bộ.'), findsOneWidget);
    expect(find.text('Không có thao tác đang chờ.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only unsent items can be removed after confirmation', (
    tester,
  ) async {
    var discards = 0;
    var rows = [intent()];
    await mount(
      tester,
      FeedRecoveryAccess(
        isCurrent: () => true,
        read: () async => rows,
        discard: (id) async {
          expect(id, key);
          discards++;
          rows = [];
        },
      ),
    );
    final discard = find.byKey(const ValueKey('feed-recovery-discard-$key'));
    final dialog = find.byType(AlertDialog);
    Future<void> openConfirmation() async {
      await tester.tap(discard);
      // The pending action shows an indeterminate progress bar behind the dialog.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(dialog, findsOneWidget);
      expect(discards, 0);
    }

    await openConfirmation();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Đóng'),
      ),
    );
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(discard, findsOneWidget);
    expect(discards, 0);

    await openConfirmation();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Hủy thao tác'),
      ),
    );
    await tester.pumpAndSettle();
    expect(discards, 1);
    expect(find.text('Đã xóa thao tác chưa gửi.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('old session data disappears and cannot trigger recovery', (
    tester,
  ) async {
    var current = true;
    var sends = 0;
    await mount(
      tester,
      FeedRecoveryAccess(
        isCurrent: () => current,
        read: () async => [intent(attempts: 1)],
        discard: (_) async {},
        recover: (_) async {
          sends++;
        },
      ),
    );
    current = false;
    await tester.tap(find.byKey(const ValueKey('feed-recovery-retry-$key')));
    await tester.pump(const Duration(seconds: 5));
    expect(
      find.text('Phiên đăng nhập đã thay đổi. Đóng cửa sổ này.'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('feed-recovery-retry-$key')),
      findsNothing,
    );
    expect(sends, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('acknowledged intent offers sync, not resend or discard', (
    tester,
  ) async {
    var rows = [
      const FeedCreateIntent(
        key: key,
        path: '/api/posts',
        body: '{}',
        createdAt: now,
        attempts: 8,
        nextAttemptAt: now + 1000,
        confirmedId: 42,
      ),
    ];
    var syncs = 0;
    await mount(
      tester,
      FeedRecoveryAccess(
        isCurrent: () => true,
        read: () async => rows,
        discard: (_) async => fail('confirmed intent cannot be discarded'),
        recover: (_) async {
          syncs++;
          rows = [];
        },
      ),
    );
    expect(find.text('Server đã xác nhận · chờ đồng bộ'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
    expect(
      find.byKey(const ValueKey('feed-recovery-discard-$key')),
      findsNothing,
    );
    await tester.tap(find.text('Đồng bộ lại'));
    await tester.pumpAndSettle();
    expect(syncs, 1);
    expect(find.text('Đã xác nhận và đồng bộ.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('backoff disables retry; terminal review has no retry', (
    tester,
  ) async {
    var rows = [intent(attempts: 1, retryAt: now + 1000)];
    await mount(
      tester,
      FeedRecoveryAccess(
        isCurrent: () => true,
        read: () async => rows,
        discard: (_) async {},
        recover: (_) async => fail('must not resend'),
      ),
    );
    final retry = find.byKey(const ValueKey('feed-recovery-retry-$key'));
    expect(tester.widget<OutlinedButton>(retry).onPressed, isNull);
    rows = [intent(attempts: 1, review: true)];
    await tester.tap(find.byKey(const ValueKey('feed-recovery-refresh')));
    await tester.pumpAndSettle();
    expect(find.text('Cần kiểm tra thủ công'), findsOneWidget);
    expect(retry, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
