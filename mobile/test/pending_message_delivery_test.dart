import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/pending_message_delivery.dart';

void main() {
  testWidgets('failed delivery wraps on narrow bubbles at large text sizes', (
    tester,
  ) async {
    var retries = 0;
    const statusKey = ValueKey('delivery-status');
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 160,
              child: PendingMessageDelivery(
                label: 'Không gửi được',
                labelKey: statusKey,
                failed: true,
                retryLabel: 'Thử lại',
                onRetry: () => retries++,
              ),
            ),
          ),
        ),
      ),
    );
    final status = find.byKey(statusKey);
    final retry = find.byKey(const ValueKey('chat-delivery-retry'));
    expect(
      tester.getTopLeft(retry).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(status).dy),
    );
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
    await tester.tap(retry);
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });
}
