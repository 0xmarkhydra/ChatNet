import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';

class _TopicsIntegrationApi extends DemoApi {
  _TopicsIntegrationApi({required this.hasPeer});
  final bool hasPeer;
  final joins = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && Uri.parse(path).path == '/api/groups/public') {
      return <Json>[
        {
          'id': 701,
          'name': 'fixture first',
          'topic': 'Study',
          'visibility': 'public',
        },
        if (hasPeer)
          {
            'id': 702,
            'name': 'fixture peer',
            'topic': 'Study',
            'visibility': 'public',
          },
        {
          'id': 703,
          'name': 'fixture other',
          'topic': 'Travel',
          'visibility': 'public',
        },
        {
          'id': 704,
          'name': 'unmatched result',
          'topic': 'Travel',
          'visibility': 'public',
        },
      ];
    }
    if (method == 'POST' && path == '/api/groups/701/join') {
      joins.add(path);
      return {'status': hasPeer ? 'pending' : 'member'};
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final sameTopicRemains in [false, true]) {
    testWidgets(
      'Joining respects remaining groups in the selected topic: $sameTopicRemains',
      (tester) async {
        tester.view.physicalSize = const Size(760, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = _TopicsIntegrationApi(hasPeer: sameTopicRemains);
        addTearDown(api.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ExploreScreen(api: api, query: 'fixture'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final tab = find.byKey(const ValueKey('explore-tab-communities'));
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        final study = find.widgetWithText(ChoiceChip, 'Study');
        await tester.tap(study);
        await tester.pumpAndSettle();
        expect(find.text('fixture other'), findsNothing);
        expect(find.text('fixture first'), findsOneWidget);
        final join = find.widgetWithText(OutlinedButton, 'Tham gia').first;
        await tester.ensureVisible(join);
        await tester.tap(join);
        await tester.pumpAndSettle();
        expect(api.joins, ['/api/groups/701/join']);
        expect(find.text('fixture first'), findsNothing);
        expect(find.text('unmatched result'), findsNothing);
        if (sameTopicRemains) {
          expect(tester.widget<ChoiceChip>(study).selected, isTrue);
          expect(find.text('fixture peer'), findsOneWidget);
          expect(find.text('fixture other'), findsNothing);
          expect(
            find.text('Đã gửi yêu cầu, đang chờ quản trị viên duyệt.'),
            findsOneWidget,
          );
        } else {
          expect(study, findsNothing);
          expect(
            tester
                .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Tất cả'))
                .selected,
            isTrue,
          );
          expect(find.text('fixture other'), findsOneWidget);
          expect(find.text('Đã tham gia cộng đồng.'), findsOneWidget);
        }
      },
    );
  }
}
