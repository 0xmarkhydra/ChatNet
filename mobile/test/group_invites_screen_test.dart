import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/group_invites_screen.dart';
import 'package:soco/localization.dart';

class _GovernanceApi extends DemoApi {
  _GovernanceApi({this.denyRequests = false});
  final bool denyRequests;
  final calls = <String>[];
  final bodies = <Json?>[];
  final links = <Json>[
    {
      'id': 5,
      'expiresAt': DateTime.now()
          .add(const Duration(hours: 5))
          .toUtc()
          .toIso8601String(),
      'maxUses': null,
      'useCount': 2,
      'revokedAt': null,
    },
  ];
  final requests = <Json>[
    {'id': 9, 'userId': 4, 'username': 'mai', 'displayName': 'Mai Trần'},
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final p = Uri.parse(path).path;
    if (!p.startsWith('/api/conversations/7/')) {
      return super.request(method, path, body);
    }
    calls.add('$method $p');
    bodies.add(body);
    if (p.endsWith('/invites') && method == 'GET') return links;
    if (p.endsWith('/invites') && method == 'POST') {
      links.insert(0, {
        'id': 6,
        'expiresAt': DateTime.now()
            .add(const Duration(days: 7))
            .toUtc()
            .toIso8601String(),
        'maxUses': null,
        'useCount': 0,
        'revokedAt': null,
      });
      return {'id': 6, 'token': 'abc123'};
    }
    if (p.endsWith('/invites/5') && method == 'DELETE') {
      links[links.indexWhere((l) => l['id'] == 5)] = {
        ...links.firstWhere((l) => l['id'] == 5),
        'revokedAt': DateTime.now().toUtc().toIso8601String(),
      };
      return {'ok': true};
    }
    if (p.endsWith('/join-requests') && method == 'GET') {
      if (denyRequests) throw const ApiError('forbidden', 403);
      return requests;
    }
    if (p.endsWith('/join-requests/9') && method == 'POST') {
      return {'ok': true};
    }
    throw StateError('unexpected $method $p');
  }
}

Future<void> _pump(
  WidgetTester tester,
  Api api, {
  Size viewport = const Size(390, 844),
  double? textScale,
}) async {
  tester.view.physicalSize = viewport;
  if (textScale != null) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(home: GroupInvitesScreen(api: api, conversationId: 7)),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('MSG-007 invite links use the web groupInvite parameter', () {
    final uri = groupInviteUri('abc123');
    expect(uri.queryParameters['groupInvite'], 'abc123');
    expect(uri.toString(), startsWith(Api.siteUrl));
    final now = DateTime.utc(2026, 12, 20);
    final later = now.add(const Duration(hours: 1)).toIso8601String();
    expect(groupInviteActive({'expiresAt': later}, now), isTrue);
    expect(
      groupInviteActive({'expiresAt': later, 'revokedAt': later}, now),
      isFalse,
    );
    expect(
      groupInviteActive({'expiresAt': now.toIso8601String()}, now),
      isFalse,
    );
    expect(
      groupInviteActive({'expiresAt': later, 'maxUses': 3, 'useCount': 3}, now),
      isFalse,
    );
  });

  testWidgets('MSG-007 creates, copies and revokes invite links', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final api = _GovernanceApi();
    await _pump(tester, api);
    expect(find.byKey(const ValueKey('group-invite-link-5')), findsOneWidget);
    expect(find.textContaining('Đã dùng 2/∞'), findsOneWidget);

    await tester.tap(find.text('7 ngày'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('group-invite-create')));
    await tester.pumpAndSettle();
    expect(api.bodies[api.calls.indexOf('POST /api/conversations/7/invites')], {
      'expiresInHours': 168,
      'maxUses': 0,
    });
    final url = find.byKey(const ValueKey('group-invite-created-url'));
    expect(url, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group-invite-copy')));
    await tester.pumpAndSettle();
    expect(copied.single, contains('groupInvite=abc123'));

    final revoke = find.byKey(const ValueKey('group-invite-revoke-5'));
    await tester.ensureVisible(revoke);
    await tester.tap(revoke);
    await tester.pumpAndSettle();
    expect(api.calls, isNot(contains('DELETE /api/conversations/7/invites/5')));
    await tester.tap(find.byKey(const ValueKey('group-invite-revoke-confirm')));
    await tester.pumpAndSettle();
    expect(api.calls, contains('DELETE /api/conversations/7/invites/5'));
    expect(find.byKey(const ValueKey('group-invite-revoke-5')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MSG-007 approves a pending join request', (tester) async {
    final api = _GovernanceApi();
    await _pump(tester, api);
    final approve = find.byKey(const ValueKey('group-join-approve-9'));
    await tester.ensureVisible(approve);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    final index = api.calls.indexOf(
      'POST /api/conversations/7/join-requests/9',
    );
    expect(index, isNonNegative);
    expect(api.bodies[index], {'approve': true});
    expect(find.byKey(const ValueKey('group-join-request-9')), findsNothing);
    expect(find.text('Không có yêu cầu đang chờ.'), findsOneWidget);
  });

  testWidgets('MSG-007 a member without approval rights sees why', (
    tester,
  ) async {
    await _pump(tester, _GovernanceApi(denyRequests: true));
    expect(
      find.text(
        'Chỉ trưởng nhóm hoặc phó nhóm được quản lý link mời và yêu cầu vào nhóm.',
      ),
      findsOneWidget,
    );
    // UP-06: the 403 is a notice card, and the approve controls stay hidden.
    expect(
      find.byKey(const ValueKey('group-invites-denied-requests')),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('group-invite-create'))).height,
      greaterThanOrEqualTo(44),
    );
    expect(find.byKey(const ValueKey('group-invite-create')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final approve in [true, false]) {
    testWidgets(
      'MSG-007 compact large-text join action submits once: approve=$approve',
      (tester) async {
        final api = _GovernanceApi();
        await _pump(
          tester,
          api,
          viewport: const Size(320, 568),
          textScale: 1.6,
        );
        final action = approve ? 'approve' : 'reject';
        final control = find.byKey(ValueKey('group-join-$action-9'));
        final scrollingList = find
            .descendant(
              of: find.byKey(const ValueKey('group-invites-list')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(control, 64, scrollable: scrollingList);
        await tester.pumpAndSettle();
        expect(control.hitTestable(), findsOneWidget);
        await tester.tap(control);
        await tester.pumpAndSettle();
        final matching = <int>[
          for (var i = 0; i < api.calls.length; i++)
            if (api.calls[i].startsWith('POST ') &&
                api.calls[i].split('/').reversed.take(2).join(':') ==
                    '9:join-requests')
              i,
        ];
        expect(matching, hasLength(1));
        expect(api.bodies[matching.single], {'approve': approve});
        expect(
          find.byKey(const ValueKey('group-join-request-9')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('MSG-007 app bar title fits compact large text with Back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _GovernanceApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      GroupInvitesScreen(api: api, conversationId: 7),
                ),
              ),
              child: const Text('Open group invites'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open group invites'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    final appBar = find.byType(AppBar);
    final title = find
        .descendant(of: appBar, matching: find.byType(Text))
        .first;
    final rich = find.descendant(of: title, matching: find.byType(RichText));
    final paragraph = tester.widget<RichText>(rich);
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: paragraph.textDirection ?? TextDirection.ltr,
      textScaler: paragraph.textScaler,
    )..layout(maxWidth: tester.getSize(rich).width);
    addTearDown(painter.dispose);
    expect(find.byType(BackButton), findsOneWidget);
    expect(
      tester.getSize(rich).height + 1,
      greaterThanOrEqualTo(painter.height),
      reason: 'All lines of the title must fit in the app bar',
    );
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('MSG-007 copy exists in $locale', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final key in [
        'title',
        'create',
        'created',
        'uses',
        'revoke',
        'revokeConfirm',
        'approve',
        'reject',
        'noPermission',
        'actionFailed',
      ]) {
        expect(tr(captured, 'group.invites.$key'), isNot('group.invites.$key'));
      }
      expect(tr(captured, 'group.invites.uses'), contains('{used}'));
    });
  }
}
