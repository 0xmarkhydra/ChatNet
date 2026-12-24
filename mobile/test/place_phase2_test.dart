import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/feed_post_links.dart';
import 'package:soco/features/discover/presentation/place_page.dart';
import 'package:soco/models/feed_models.dart';

class _Api extends Fake implements Api {
  @override
  Json get user => {'id': 7};
  bool paged = false;
  final calls = <String>[];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    if (method != 'GET') return null;
    if (path.contains('/posts?')) {
      return {
        'items': [
          {
            'id': 4,
            'content': 'Trip',
            'topics': ['Du lịch'],
            'placeName': 'Đà Lạt',
            'author': 'an',
          },
        ],
        'hasMore': false,
      };
    }
    if (paged && !path.contains('offset=')) {
      return List.generate(
        80,
        (i) => {
          'id': 'poi-$i',
          'name': 'Place $i',
          'kind': 'poi',
          'provinceCode': '01',
          'province': 'Hà Nội',
        },
      );
    }
    return [
      {
        'id': 'wd-Q25281',
        'name': 'Đà Lạt',
        'provinceCode': '68',
        'kind': 'area',
        'province': 'Lâm Đồng',
        'latitude': 11.94,
        'longitude': 108.43,
        'saved': false,
      },
      {
        'id': 'vn-68',
        'name': 'Lâm Đồng',
        'provinceCode': '68',
        'kind': 'province',
        'province': 'Lâm Đồng',
        'latitude': 11.69,
        'longitude': 108.04,
        'saved': false,
      },
    ];
  }
}

void main() {
  test('place links validate origin, ID and duplicate arguments', () {
    const path = '/discover?tab=places&place=wd-Q25281';
    expect(placeFromSharedUri(Uri.parse(path)), 'wd-Q25281');
    expect(
      placeFromSharedUri(Uri.parse('https://chat.codelocal.cloud$path')),
      'wd-Q25281',
    );
    for (final value in [
      'https://other.invalid$path',
      '$path&place=vn-01',
      '$path/extra',
      '/discover?tab=topics&place=vn-01',
    ]) {
      expect(placeFromSharedUri(Uri.parse(value)), isNull);
    }
    expect(topicFromSharedUri(Uri.parse(path)), isNull);
  });
  test('feed transport preserves the explicit place separately from GPS', () {
    final p = FeedPost.fromJson({
      'id': 7,
      'author': 'an',
      'content': 'hello',
      'likes': 0,
      'liked': false,
      'createdAt': '2026-10-10',
      'comments': [],
      'place': {'id': 'vn-01', 'name': 'Hà Nội'},
    });
    expect(p.toJson()['place'], {'id': 'vn-01', 'name': 'Hà Nội'});
    expect(p.toJson().containsKey('publishLocation'), isFalse);
  });
  testWidgets(
    'place picker only returns an explicit choice, without coordinates',
    (tester) async {
      final api = _Api();
      Json? selection;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  selection = await pickPlace(ctx, api);
                },
                child: const Text('Pick'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Pick'));
      await tester.pumpAndSettle();
      expect(selection, isNull);
      await tester.tap(find.text('Đà Lạt'));
      await tester.pumpAndSettle();
      expect(selection, {'id': 'wd-Q25281', 'name': 'Đà Lạt'});
    },
  );
  testWidgets(
    'a shared link resolves on a later page and rejects short feedback',
    (tester) async {
      final api = _Api()..paged = true;
      await tester.pumpWidget(
        MaterialApp(
          home: PlacePage(api: api, initialId: 'wd-Q25281'),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.calls[1], contains('offset=80'));
      expect(find.text('Trip'), findsOneWidget);
      await tester.ensureVisible(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      final send = find.widgetWithText(TextButton, 'Gửi góp ý');
      await tester.enterText(find.byType(TextField), '  abc  ');
      await tester.pump();
      expect(tester.widget<TextButton>(send).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'A new name');
      await tester.pump();
      await tester.ensureVisible(send);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(api.calls.last, 'PUT /api/feed/places/wd-Q25281/feedback');
    },
  );

  testWidgets('list, save, destination and post navigation on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _Api();
    int? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => openPlaces(ctx, api, (id) => opened = id),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lưu địa điểm').first);
    await tester.pumpAndSettle();
    expect(api.calls.last, 'PUT /api/feed/places/wd-Q25281/save');
    await tester.tap(find.text('Đã lưu'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Bỏ lưu'), findsOneWidget);
    await tester.tap(find.text('Đà Lạt'));
    await tester.pumpAndSettle();
    expect(find.text('# Du lịch'), findsOneWidget);
    await tester.tap(find.text('Trip'));
    await tester.pumpAndSettle();
    expect(opened, 4);
  });
}
