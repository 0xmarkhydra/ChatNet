import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/contact_friend_profile_sheet.dart';

class RealAccountApi extends DemoApi {
  int directRequests = 0;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/conversations/direct') directRequests++;
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('unsupported real calls do not create conversations', (
    tester,
  ) async {
    final api = RealAccountApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContactFriendProfileSheet(
            person: const {'username': 'friend', 'displayName': 'Friend'},
            metadata: const {},
            api: api,
            onMessage: () {},
            onViewProfile: () {},
            onUpdateMetadata: (_) async {},
            onUnfriend: () async {},
            onBlock: () async {},
            onReport: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Gọi thoại'));
    await tester.pump();
    expect(api.directRequests, 0);
    expect(find.text('Cuộc gọi trên mobile chưa được hỗ trợ.'), findsOneWidget);
  });
}
