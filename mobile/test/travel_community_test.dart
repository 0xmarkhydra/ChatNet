import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/discover/data/travel_community_repository.dart';
import 'package:soco/features/discover/presentation/travel_community_screen.dart';
import 'package:soco/features/discover/presentation/travel_community_editor.dart';

const place = {'id': 'vn-01', 'name': 'Hanoi'};
const topic = {'key': 'trekking', 'name': 'Trekking'};

class _Api extends Fake implements Api {
  @override
  int get generation => 1;
  @override
  Json get user => {'id': 7, 'username': 'owner'};
  final calls = <String>[];
  final writes = <Json>[];
  bool reject = false, enabled = true;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    if (method != 'GET') {
      writes.add({'path': path, 'body': body});
      if (reject) throw StateError('offline');
      if (path.endsWith('/local-preference')) {
        enabled = body!['enabled'] == true;
      }
      return {'id': 1};
    }
    if (path.startsWith('/api/feed/places?')) {
      expect(Uri.parse(path).queryParameters['limit'], '80');
      return [place];
    }
    if (path.startsWith('/api/feed/topics?')) return [topic];
    if (path.endsWith('/trips')) return [];
    if (path.endsWith('/local-preference')) return {'enabled': enabled};
    if (path.contains('/locals?')) {
      return {
        'items': [
          {'userId': 9, 'username': 'guide', 'posts': 2, 'examplePost': 42},
        ],
        'hasMore': false,
      };
    }
    if (path.contains('/entries?')) return {'items': [], 'hasMore': false};
    throw StateError(path);
  }
}

void main() {
  test('repository encodes filters and reads list response shape', () async {
    final api = _Api(), repo = TravelCommunityRepository(api);
    final opts = await repo.options();
    expect(opts.places.single['id'], 'vn-01');
    expect(opts.topics.single['key'], 'trekking');
    await repo.page('companion', {
      'place': 'vn-01',
      'q': 'đi bộ',
      'from': '2027-01-01',
      'to': '2027-01-05',
    }, 9);
    final uri = Uri.parse(api.calls.last.substring(4));
    expect(uri.queryParameters['kind'], 'companion');
    expect(uri.queryParameters['q'], 'đi bộ');
    expect(uri.queryParameters['before'], '9');
  });
  testWidgets('private creation, network failure and idempotent retry', (
    tester,
  ) async {
    final api = _Api()..reject = true;
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityEditor(
          repository: TravelCommunityRepository(api),
          options: const HubOptions([place], [topic], []),
          kind: 'question',
          place: 'vn-01',
          topic: 'trekking',
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).at(0), 'Question');
    await tester.enterText(find.byType(TextFormField).at(1), 'Which route?');
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      false,
    );
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(api.writes.single['body'], containsPair('published', false));
    api.reject = false;
    await tester.ensureVisible(find.byType(FilledButton));
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(api.writes.length, 2);
    expect(api.writes[0], api.writes[1]);
  });
  testWidgets('locals require a destination and consent can be revoked', (
    tester,
  ) async {
    final api = _Api();
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelCommunityScreen(api: api, initialPlace: 'vn-01'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Người có kinh nghiệm'));
    await tester.pumpAndSettle();
    expect(find.text('@guide'), findsOneWidget);
    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(api.enabled, false);
    expect(tester.takeException(), isNull);
  });
}
