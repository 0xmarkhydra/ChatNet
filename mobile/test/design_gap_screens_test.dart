import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/conversation_details_screen.dart';
import 'package:soco/features/search/presentation/global_search_screen.dart';
import 'package:soco/features/settings/presentation/security_sessions_screen.dart';

void main() {
  testWidgets('global search lists people and chats from demo data', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: GlobalSearchScreen(
          api: DemoApi(),
          initialQuery: 'linh',
          onOpenConversation: (_) {},
          onOpenFeedPost: (_) {},
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('search-person-2')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('global-search-tab-people')));
    await t.pump();
    expect(find.byKey(const ValueKey('search-person-2')), findsOneWidget);
  });

  testWidgets('security screen shows sessions and revoke-others', (t) async {
    await t.pumpWidget(MaterialApp(home: SecuritySessionsScreen(api: DemoApi())));
    await t.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('security-session-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('security-revoke-others')), findsOneWidget);
  });

  testWidgets('details screen renders sections', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: ConversationDetailsScreen(
          conversation: {'name': 'Nhóm', 'type': 'group', 'memberCount': 8},
          admin: [DetailsEntry('Chủ đề nhóm (Topics)', '4 chủ đề')],
        ),
      ),
    );
    expect(find.text('Quản trị nhóm'.toUpperCase()), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('details-Chủ đề nhóm (Topics)')));
    await t.pump();
    expect(find.text('Tính năng đang phát triển'), findsOneWidget);
  });
}
