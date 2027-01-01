import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _OptionsApi extends DemoApi {
  _OptionsApi() {
    final post = {
      ...posts.first,
      'id': 1,
      'author': user['username'],
      'content': 'Original fixture',
      'visibility': 'private',
      'saved': false,
      'attachments': <Json>[],
    };
    posts
      ..clear()
      ..add(post);
  }

  int saves = 0;
  int deletes = 0;
  bool failDelete = false;
  bool pagedSearch = false;
  final searchAnchors = <String?>[];
  final pendingSearchPage = Completer<List<Json>>();
  int edits = 0;
  Completer<Json>? pendingSave;
  Json get savedPost => {...posts.first, 'saved': true};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    final uri = Uri.parse(path);
    if (method == 'GET' &&
        uri.path == '/api/posts' &&
        uri.queryParameters.containsKey('q')) {
      if (pagedSearch) {
        final before = uri.queryParameters['before'];
        searchAnchors.add(before);
        if (before == '7') return pendingSearchPage.future;
        if (before == '3') {
          return Future.value(<Json>[
            {...posts.first, 'id': 2},
          ]);
        }
        return Future.value(<Json>[
          posts.first,
          for (final id in [10, 9, 8, 7]) {...posts.first, 'id': id},
        ]);
      }
      return Future.value(<Json>[
        posts.first,
        {...posts.first, 'id': 2, 'content': 'Second fixture'},
      ]);
    }
    if (method == 'POST' && path == '/api/posts/1/save') {
      saves++;
      return pendingSave?.future ?? Future.value(savedPost);
    }
    if (method == 'DELETE' && path == '/api/posts/1') {
      deletes++;
      if (failDelete) {
        return Future.error(const ApiError('fixture delete failed'));
      }
      return Future.value(<String, dynamic>{});
    }
    if (method == 'PATCH' && path == '/api/posts/1') {
      edits++;
      return Future.value({...posts.first, ...?body});
    }
    return super.request(method, path, body);
  }
}

final options = find.byKey(const ValueKey('feed-post-options-1'));
final sheet = find.byKey(const ValueKey('feed-post-options-sheet'));
final dialog = find.byType(AlertDialog);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _OptionsApi api, {
  String query = '',
  double height = 1600,
}) async {
  tester.view.physicalSize = Size(390, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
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
          body: FeedScreen(api: api, query: query),
        ),
      ),
    ),
  );
  if (query.isNotEmpty) await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  await _tap(tester, options);
  expect(sheet, findsOneWidget);
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('current post save updates the visible option once', (
    tester,
  ) async {
    final api = _OptionsApi();
    await _open(tester, api);
    await _tap(tester, find.text('Lưu bài viết'));
    expect(api.saves, 1);
    await _tap(tester, options);
    expect(find.text('Bỏ lưu bài viết'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('old post menu cannot start a save in a different visit', (
    tester,
  ) async {
    final api = _OptionsApi();
    await _open(tester, api);
    api.generation++;
    await _tap(tester, find.text('Lưu bài viết'));
    expect(api.saves, 0);
    await _close(tester);
  });

  testWidgets('late save response cannot change the active post snapshot', (
    tester,
  ) async {
    final api = _OptionsApi()..pendingSave = Completer<Json>();
    await _open(tester, api);
    await _tap(tester, find.text('Lưu bài viết'));
    expect(api.saves, 1);
    api.generation++;
    api.pendingSave!.complete(api.savedPost);
    await tester.pumpAndSettle();
    await _tap(tester, options);
    expect(find.text('Lưu bài viết'), findsOneWidget);
    expect(find.text('Bỏ lưu bài viết'), findsNothing);
    await _close(tester);
  });

  testWidgets('delete confirmation only belongs to the original visit', (
    tester,
  ) async {
    final api = _OptionsApi();
    await _open(tester, api);
    await _tap(
      tester,
      find.descendant(of: sheet, matching: find.byType(ListTile)).last,
    );
    expect(dialog, findsOneWidget);
    api.generation++;
    await _tap(
      tester,
      find.descendant(of: dialog, matching: find.byType(FilledButton)),
    );
    expect(api.deletes, 0);
    expect(find.byKey(const ValueKey('feed-post-1')), findsOneWidget);
    await _close(tester);
  });

  testWidgets('old edit form cannot apply its local draft to a new visit', (
    tester,
  ) async {
    final api = _OptionsApi();
    await _open(tester, api);
    await _tap(tester, find.text('Chỉnh sửa bài viết'));
    final field = find.widgetWithText(TextField, 'Nội dung bài viết');
    final submit = find.widgetWithText(FilledButton, 'Lưu thay đổi');
    await tester.enterText(field, 'Edited fixture');
    await tester.pumpAndSettle();
    api.generation++;
    await _tap(tester, submit);
    expect(api.edits, 0);
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, 'Edited fixture');
    await _close(tester);
  });

  for (final fails in [false, true]) {
    testWidgets('search removes only a server-confirmed deleted row ($fails)', (
      tester,
    ) async {
      final api = _OptionsApi()..failDelete = fails;
      await _open(tester, api, query: 'fixture');
      final first = find.byKey(const ValueKey('feed-row-1'));
      final second = find.byKey(const ValueKey('feed-row-2'));
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      await _tap(
        tester,
        find.descendant(of: sheet, matching: find.byType(ListTile)).last,
      );
      await _tap(
        tester,
        find.descendant(of: dialog, matching: find.byType(FilledButton)),
      );
      expect(api.deletes, 1);
      expect(first, fails ? findsOneWidget : findsNothing);
      expect(second, findsOneWidget);
      await _close(tester);
    });
  }

  testWidgets('pending search page cannot resurrect a confirmed removed row', (
    tester,
  ) async {
    final api = _OptionsApi()..pagedSearch = true;
    await _open(tester, api, query: 'fixture', height: 5500);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    final more = find.widgetWithText(OutlinedButton, 'Tải thêm bài viết');
    await _tap(tester, more);
    expect(api.searchAnchors, [null, '7']);
    await _tap(tester, options);
    await _tap(
      tester,
      find.descendant(of: sheet, matching: find.byType(ListTile)).last,
    );
    await _tap(
      tester,
      find.descendant(of: dialog, matching: find.byType(FilledButton)),
    );
    expect(api.deletes, 1);
    expect(find.byKey(const ValueKey('feed-row-1')), findsNothing);
    api.pendingSearchPage.complete([
      api.posts.first,
      for (final id in [6, 5, 4, 3]) {...api.posts.first, 'id': id},
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-row-1')), findsNothing);
    expect(find.byKey(const ValueKey('feed-row-6')), findsOneWidget);
    await _tap(tester, more);
    expect(api.searchAnchors, [null, '7', '3']);
    expect(find.byKey(const ValueKey('feed-row-2')), findsOneWidget);
    await _close(tester);
  });
}
