import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _ExploreFriendFailureApi extends DemoApi {
  _ExploreFriendFailureApi({required this.direction});

  static const marker = 'fixture-friend-technical-detail';
  static const person = <String, dynamic>{
    'id': 701,
    'username': 'fixture_friend',
    'displayName': 'Fixture Friend',
  };
  final String direction;
  final attempts = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      return <Json>[person];
    }
    if (method == 'GET' && path == '/api/friends') {
      return <Json>[];
    }
    if (method == 'GET' && path == '/api/friends/requests') {
      return <Json>[
        if (direction != 'none') {'id': 701, 'direction': direction},
      ];
    }
    if ((method == 'POST' || method == 'DELETE') &&
        Uri.parse(path).path.startsWith('/api/friends/701')) {
      attempts.add('$method $path');
      throw const ApiError(marker, 503);
    }
    return super.request(method, path, body);
  }
}

void main() {
  const cases = {
    'none': ('Kết bạn', 'POST /api/friends/701'),
    'incoming': ('Chấp nhận', 'POST /api/friends/701/accept'),
    'outgoing': ('Hủy lời mời', 'DELETE /api/friends/701?direction=outgoing'),
  };
  for (final entry in cases.entries) {
    testWidgets('Explore friend failure is safe: ${entry.key}', (tester) async {
      tester.view.physicalSize = const Size(760, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ExploreFriendFailureApi(direction: entry.key);
      addTearDown(api.dispose);
      Json? opened;
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: ExploreScreen(
                api: api,
                query: '',
                onOpenConversation: (room) => opened = room,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final people = find.byKey(const ValueKey('explore-tab-people'));
      await tester.ensureVisible(people);
      await tester.tap(people);
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(ListTile, 'Fixture Friend');
      final (label, request) = entry.value;
      final action = find.descendant(
        of: tile,
        matching: find.widgetWithText(TextButton, label),
      );
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();

      expect(find.text('Could not update the friend request.'), findsOneWidget);
      expect(find.textContaining(_ExploreFriendFailureApi.marker), findsNothing);
      expect(tester.widget<TextButton>(action).onPressed, isNotNull);
      expect(api.attempts, [request]);
      expect(opened, isNull);
      expect(tester.takeException(), isNull);
    });
  }
}
