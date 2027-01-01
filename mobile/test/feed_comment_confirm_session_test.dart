import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';
import 'package:soco/demo.dart';

class _EditDeleteApi extends DemoApi {
  final mutations = <String>[];

  _EditDeleteApi() {
    posts.first['attachments'] = <Json>[];
    posts.first['comments'] = <Json>[
      {
        'id': 1,
        'author': user['username'],
        'content': 'My fixture comment',
        'createdAt': DateTime.now().toIso8601String(),
      },
    ];
    stories.clear();
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/posts/1/comments/1' &&
        (method == 'PATCH' || method == 'DELETE')) {
      mutations.add(method);
      return Future.value({
        ...posts.first,
        'comments': method == 'DELETE'
            ? <Json>[]
            : <Json>[
                {
                  'id': 1,
                  'author': user['username'],
                  'content': body?['content'],
                },
              ],
      });
    }
    return super.request(method, path, body);
  }
}

void main() {
  Future<void> openComment(WidgetTester tester, _EditDeleteApi api) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: buildSocoTheme(),
          builder: (_, child) => ShadTheme(
            data: socoShadTheme,
            child: ShadAppBuilder(child: child),
          ),
          home: Scaffold(
            body: FeedScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final comment = find.byKey(const ValueKey('feed-post-comment-1')).first;
    final scroll = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(comment, 200, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(comment.hitTestable());
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('post-comment-menu-1'));
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu.hitTestable());
    await tester.pumpAndSettle();
  }

  for (final method in ['PATCH', 'DELETE']) {
    for (final changed in [false, true]) {
      testWidgets('comment $method confirmation changed session=$changed', (
        tester,
      ) async {
        final api = _EditDeleteApi();
        addTearDown(api.dispose);
        await openComment(tester, api);
        await tester.tap(
          find.text(method == 'PATCH' ? 'Sửa bình luận' : 'Xóa bình luận'),
        );
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        if (method == 'PATCH') {
          final editor = find.descendant(
            of: dialog,
            matching: find.byType(TextField),
          );
          await tester.enterText(editor, 'Edited fixture comment');
        }
        if (changed) api.generation++;
        final confirm = find.descendant(
          of: dialog,
          matching: find.byType(FilledButton),
        );
        expect(confirm.hitTestable(), findsOneWidget);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(api.mutations, changed ? isEmpty : equals([method]));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    }
  }
}
