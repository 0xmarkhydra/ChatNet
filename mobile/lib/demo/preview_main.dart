import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app.dart';
import '../demo.dart';
import '../widgets.dart' show PreviewAvatars;

/// Local preview with a signed-in DemoApi, no backend. Run:
/// flutter run -d web-server --web-port 8124 -t lib/demo/preview_main.dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Demo data only: never let a release or profile build start from here.
  if (!kDebugMode) {
    throw StateError('Demo preview requires a debug build.');
  }
  final api = DemoApi();
  api.session!['user'].addAll({
    'demoDestination': 'Tokyo',
    'demoNote': 'Mã đặt phòng Shibuya Hotel',
    'demoPassport': {
      'isOwner': true,
      'geographyStatus': 'ready',
      'provincesVisited': 18,
      'provincesTotal': 34,
      'countriesCount': 14,
      'tripsCount': 5,
      'provinces': [
        for (final (i, code) in [
          '01',
          '48',
          '46',
          '68',
          '56',
          '22',
          '79',
        ].indexed)
          {'code': code, 'firstVisitedAt': '2026-0${i + 1}-12T00:00:00Z'},
      ],
      'countries': [
        for (final (i, code) in ['VN', 'JP', 'KR', 'TH'].indexed)
          {'code': code, 'firstVisitedAt': '2026-0${i + 2}-20T00:00:00Z'},
      ],
      'badges': [
        'first_checkin',
        'ten_provinces',
        'east_asia',
        'ten_countries',
      ],
      'currentTrip': {
        'title': 'Tokyo — Kamakura 2026',
        'destination': 'Tokyo',
        // Stops for the passport stamps: two behind, one today, two ahead.
        'stages': [
          for (final (offset, place) in [
            (-3, 'Narita'),
            (-1, 'Shibuya'),
            (0, 'Tokyo'),
            (1, 'Kamakura'),
            (2, 'Enoshima'),
          ])
            {
              'id': place,
              'placeName': place,
              'day': DateTime.now()
                  .toUtc()
                  .add(Duration(days: offset))
                  .toIso8601String()
                  .substring(0, 10),
            },
        ],
      },
    },
  });
  api.preferences['autoTranslate'] = false;
  api.posts.first['attachments'].first['url'] = 'asset:skyline';
  api.posts.first['attachments'].add({
    'url': 'asset:coast',
    'kind': 'image',
    'name': 'Kamakura',
  });
  api.posts.first['content'] =
      'Hoàng hôn đầu đông ở Tokyo đẹp đến nao lòng! Ai đang gần khu Shibuya Sky tối nay đi uống cà phê chung nhé? #travel';
  for (final author in ['Minh Anh', 'Lina', 'Alex Chen']) {
    api.stories.add({
      ...api.stories.first,
      'id': api.stories.length + 1,
      'author': author,
    });
  }
  runApp(
    PreviewAvatars(
      images: const {
        'Linh Nguyễn': 'coffee',
        'linhnguyen': 'coffee',
        'Minh Anh': 'friends',
        'minhanh': 'friends',
        'Lina': 'lantern',
        'Alex Chen': 'portrait',
        'alexchen': 'portrait',
        'Sovo Design Team': 'coast',
      },
      child: SocoApp(api: api),
    ),
  );
}
