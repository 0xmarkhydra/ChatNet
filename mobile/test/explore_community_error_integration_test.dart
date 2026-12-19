import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _CommunityErrorApi extends DemoApi {
  static const marker = 'fixture-technical-detail';
  bool failList = true;
  int loads = 0;
  int joins = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && Uri.parse(path).path == '/api/groups/public') {
      loads++;
      if (failList) throw const ApiError(marker, 503);
      return <Json>[
        {
          'id': 701,
          'name': 'fixture group',
          'topic': 'Study',
          'visibility': 'public',
        },
      ];
    }
    if (method == 'POST' && path == '/api/groups/701/join') {
      joins++;
      throw const ApiError(marker, 503);
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'Community feedback stays safe, retry is explicit and failed join retains group',
    (tester) async {
      tester.view.physicalSize = const Size(760, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _CommunityErrorApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: ExploreScreen(api: api, query: 'fixture'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find.byKey(const ValueKey('explore-tab-communities'));
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(
        find.text('Public communities could not be loaded. Please try again.'),
        findsOneWidget,
      );
      expect(find.textContaining(_CommunityErrorApi.marker), findsNothing);
      expect(api.loads, 1);
      expect(api.joins, 0);
      api.failList = false;
      final retry = find.text('Thử lại');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(api.loads, 2);
      expect(find.text('fixture group'), findsOneWidget);
      final join = find.text('Tham gia');
      await tester.ensureVisible(join);
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(
        find.text('Could not join the community. Please try again.'),
        findsOneWidget,
      );
      expect(find.textContaining(_CommunityErrorApi.marker), findsNothing);
      expect(find.text('fixture group'), findsOneWidget);
      expect(join, findsOneWidget);
      expect(api.joins, 1);
      expect(api.loads, 2);
    },
  );
}
