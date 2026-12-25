import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/contact_card_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/models/contact_card_link.dart';

const _origin = 'https://chat.example.test';

void main() {
  testWidgets('CC-D2 preview requires explicit confirmation before sharing', (
    tester,
  ) async {
    final api = DemoApi();
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await pickContactCardUsername(context, api);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    // The demo answers after a short delay without scheduling a frame.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('contact-card-option-linhnguyen')),
    );
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.byKey(const ValueKey('contact-card-preview')));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.text('Đổi người nhận'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    await tester.tap(find.byKey(const ValueKey('contact-card-preview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-confirm-send')));
    await tester.pumpAndSettle();
    expect(result, 'linhnguyen');
  });
  test('round-trips a username', () {
    final url = contactCardUrl('alice.b', origin: _origin);
    expect(url, 'https://chat.example.test/?connect=alice.b');
    expect(contactCardUsername(url, origin: _origin), 'alice.b');
    expect(contactCardUsername('  $url  ', origin: _origin), 'alice.b');
  });

  test(
    'rejects anything that is not exactly one connect link of this site',
    () {
      for (final text in [
        'hello https://chat.example.test/?connect=alice',
        'https://other.example.test/?connect=alice',
        'https://chat.example.test/?connect=alice&x=1',
        'https://chat.example.test/?connect=alice&connect=bob',
        'https://chat.example.test/?connect=a',
        'https://chat.example.test/?connect=-alice',
        'https://chat.example.test/?connect=alice#frag',
        'https://chat.example.test/post/1',
        'connect=alice',
        '',
      ]) {
        expect(
          contactCardUsername(text, origin: _origin),
          isNull,
          reason: text,
        );
      }
    },
  );
}
