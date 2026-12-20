import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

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

class _SoloCommunityApi extends _TopicsIntegrationApi {
  _SoloCommunityApi({required bool pending}) : super(hasPeer: pending);

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && Uri.parse(path).path == '/api/groups/public') {
      final groups = (await super.request(method, path, body)) as List<Json>;
      return groups.take(1).toList();
    }
    return super.request(method, path, body);
  }
}

class _LocalizedDirectoryApi extends DemoApi {
  final joins = <String>[];
  final joinReply = Completer<Json>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && Uri.parse(path).path == '/api/groups/public') {
      return <Json>[
        {
          'id': 711,
          'name': 'fixture single member',
          'topic': 'Study',
          'visibility': 'public',
          'memberCount': 1,
        },
      ];
    }
    if (method == 'POST' && path == '/api/groups/711/join') {
      joins.add(path);
      return joinReply.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  const localizedDirectory = {
    'en': ('All', 'Members: 1', 'Join', 'Joining…'),
    'zh': ('全部', '1 位成员', '加入', '正在处理…'),
    'ja': ('すべて', 'メンバー：1 人', '参加', '処理中…'),
    'ko': ('전체', '멤버 1명', '가입', '처리 중…'),
  };
  for (final entry in localizedDirectory.entries) {
    testWidgets('Community directory localized controls: ${entry.key}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(760, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _LocalizedDirectoryApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(body: ExploreScreen(api: api, query: 'fixture')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find.byKey(const ValueKey('explore-tab-communities'));
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();

      final (all, members, join, working) = entry.value;
      expect(find.widgetWithText(ChoiceChip, all), findsOneWidget);
      expect(find.text(members), findsOneWidget);
      final joinButton = find.widgetWithText(OutlinedButton, join);
      await tester.ensureVisible(joinButton);
      await tester.tap(joinButton);
      await tester.pump();
      final workingButton = find.widgetWithText(OutlinedButton, working);
      expect(workingButton, findsOneWidget);
      await tester.tap(workingButton);
      expect(api.joins, ['/api/groups/711/join']);
      api.joinReply.complete({'status': 'member'});
      await tester.pumpAndSettle();
      expect(find.text('fixture single member'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final pending in [false, true]) {
    testWidgets('Last community keeps feedback: pending=$pending', (tester) async {
      tester.view.physicalSize = const Size(760, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _SoloCommunityApi(pending: pending);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(body: ExploreScreen(api: api, query: 'fixture')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find.byKey(const ValueKey('explore-tab-communities'));
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      final topic = find.widgetWithText(ChoiceChip, 'Study');
      expect(topic, findsOneWidget);
      await tester.tap(topic);
      await tester.pumpAndSettle();
      final join = find.widgetWithText(OutlinedButton, 'Join');
      await tester.ensureVisible(join);
      await tester.tap(join);
      await tester.pumpAndSettle();

      expect(api.joins, ['/api/groups/701/join']);
      expect(find.text('fixture first'), findsNothing);
      expect(topic, findsNothing);
      expect(
        find.text('No public communities to suggest right now.'),
        findsOneWidget,
      );
      expect(
        find.text(pending
            ? 'Request sent. Waiting for an admin to approve.'
            : 'You joined the community.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  const localizedFeedback = {
    'en': (
      'You joined the community.',
      'Request sent. Waiting for an admin to approve.',
    ),
    'zh': ('已加入社区。', '已发送申请，等待管理员批准。'),
    'ja': ('コミュニティに参加しました。', 'リクエストを送信しました。管理者の承認をお待ちください。'),
    'ko': ('커뮤니티에 가입했습니다.', '요청을 보냈습니다. 관리자 승인을 기다리고 있습니다.'),
  };

  for (final entry in localizedFeedback.entries) {
    for (final pending in [false, true]) {
      testWidgets(
        'Community join feedback: ${entry.key} pending=$pending',
        (tester) async {
          tester.view.physicalSize = const Size(760, 860);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final api = _TopicsIntegrationApi(hasPeer: pending);
          addTearDown(api.dispose);
          await tester.pumpWidget(
            UiTranslations(
              locale: entry.key,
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
          await tester.tap(find.widgetWithText(ChoiceChip, 'Study'));
          await tester.pumpAndSettle();
          final join = find.widgetWithText(
            OutlinedButton,
            localizedDirectory[entry.key]!.$3,
          ).first;
          await tester.ensureVisible(join);
          await tester.tap(join);
          await tester.pumpAndSettle();

          final (joined, requested) = entry.value;
          expect(find.text(pending ? requested : joined), findsOneWidget);
          expect(find.text(pending ? joined : requested), findsNothing);
          expect(api.joins, ['/api/groups/701/join']);
          expect(find.text('fixture first'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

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
