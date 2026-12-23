import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/group_invites_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

class _InvitesFakeApi extends DemoApi {
  _InvitesFakeApi({this.forbid = false});

  final bool forbid;

  @override
  Future<dynamic> request(String method, String path, [dynamic body]) async {
    if (forbid) {
      throw ApiError('forbidden', 403);
    }
    if (method == 'GET' && path.endsWith('/invites')) {
      return [
        {
          'id': 1,
          'expiresAt': DateTime.now()
              .add(const Duration(days: 2))
              .toIso8601String(),
          'useCount': 3,
          'maxUses': 20,
        },
      ];
    }
    if (method == 'GET' && path.endsWith('/join-requests')) {
      return [
        {'id': 9, 'displayName': 'Khanh Nguyen', 'username': 'khanh'},
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('UP-06 renders segmented tabs, link card and join request card', (
    tester,
  ) async {
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: GroupInvitesScreen(
            api: _InvitesFakeApi(),
            conversationId: 7,
            groupName: 'Tokyo Trip 2026',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tokyo Trip 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('group-invite-link-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-invites-tab-requests')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-join-request-9')), findsOneWidget);
  });

  testWidgets('UP-06 shows 403 notice when user cannot manage invites', (
    tester,
  ) async {
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: GroupInvitesScreen(
            api: _InvitesFakeApi(forbid: true),
            conversationId: 7,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-invite-create')), findsNothing);
    expect(
      find.text(
        'Chỉ trưởng nhóm hoặc phó nhóm được quản lý link mời và yêu cầu vào nhóm.',
      ),
      findsWidgets,
    );
  });
}
