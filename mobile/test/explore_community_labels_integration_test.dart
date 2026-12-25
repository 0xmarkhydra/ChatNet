import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

class _CommunityDirectoryFixture extends DemoApi {
  final joinResponse = Completer<Json>();
  final joins = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && Uri.parse(path).path == '/api/groups/public') {
      return <Json>[
        {
          'id': 711,
          'name': 'Fixture public community',
          'description': 'Fixture community description',
          'visibility': 'public',
          'topic': 'Fixture theme',
          'memberCount': 1,
        },
      ];
    }
    if (method == 'POST' && path == '/api/groups/711/join') {
      joins.add(path);
      return joinResponse.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  const cases = {
    'vi': (
      'Tất cả',
      '1 thành viên',
      'Tham gia',
      'Đang xử lý…',
      'member',
      'Đã tham gia cộng đồng.',
      'Chưa có cộng đồng gợi ý. Hiện chưa có cộng đồng công khai phù hợp.',
    ),
    'en': (
      'All',
      'Members: 1',
      'Join',
      'Joining…',
      'pending',
      'Request sent. Waiting for an admin to approve.',
      'No public communities to suggest right now.',
    ),
    'zh': ('全部', '1 位成员', '加入', '正在处理…', 'member', '已加入社区。', '暂无可推荐的公开社区。'),
    'ja': (
      'すべて',
      'メンバー：1 人',
      '参加',
      '処理中…',
      'pending',
      'リクエストを送信しました。管理者の承認をお待ちください。',
      '現在、おすすめできる公開コミュニティはありません。',
    ),
    'ko': (
      '전체',
      '멤버 1명',
      '가입',
      '처리 중…',
      'member',
      '커뮤니티에 가입했습니다.',
      '현재 추천할 공개 커뮤니티가 없습니다.',
    ),
  };
  for (final entry in cases.entries) {
    testWidgets('FigCraft community copy and terminal feedback: ${entry.key}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _CommunityDirectoryFixture();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: ExploreScreen(api: api, query: ''),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('explore-shortcut-communities')),
      );
      await tester.pumpAndSettle();
      final (all, count, join, working, status, notice, empty) = entry.value;
      expect(find.widgetWithText(ChoiceChip, all), findsWidgets);
      expect(find.text(count), findsOneWidget);
      final action = find.widgetWithText(OutlinedButton, join);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pump();
      expect(find.text(working), findsOneWidget);
      expect(api.joins, ['/api/groups/711/join']);
      api.joinResponse.complete({'status': status});
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);
      expect(find.text(empty), findsOneWidget);
      expect(find.text('Fixture public community'), findsNothing);
      expect(find.text('Fixture theme'), findsNothing);
      expect(api.joins, ['/api/groups/711/join']);
      expect(tester.takeException(), isNull);
    });
  }
}
