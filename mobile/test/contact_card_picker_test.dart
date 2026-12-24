import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/contact_card_picker.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

class _FriendsApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [dynamic body]) async {
    if (method == 'GET' && path == '/api/friends') {
      return [
        {
          'status': 'accepted',
          'username': 'minhanh',
          'displayName': 'Minh Anh',
          'phone': '+84 901 234 567',
        },
        {
          'status': 'accepted',
          'username': 'mayachen',
          'displayName': 'Maya Chen',
        },
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('CC-D2/D3 picks friend, toggles privacy and confirms send', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  picked = await pickContactCardUsername(
                    context,
                    _FriendsApi(),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('contact-card-filter-all')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('contact-card-option-minhanh')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contact-card-preview')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('contact-card-toggle-phone')));
    await tester.pumpAndSettle();
    expect(find.text('+84 901 234 567'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('contact-card-toggle-qr')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('contact-card-confirm-send')));
    await tester.pumpAndSettle();
    expect(picked, 'minhanh');
  });
}
