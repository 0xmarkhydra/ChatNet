import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/feed_story_create_sheet.dart';
import 'package:soco/feed_story_viewer.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

final class _StoryFile extends PlatformFile {
  _StoryFile({this.pendingBytes});
  final Completer<Uint8List>? pendingBytes;

  @override
  final String name = 'fixture.png';

  @override
  Future<Uint8List> readAsBytes() =>
      pendingBytes?.future ??
      Future.value(Uint8List.fromList([137, 80, 78, 71]));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StoryApi extends DemoApi {
  _StoryApi({
    this.deferUpload = false,
    this.deferPublish = false,
    this.deferDelete = false,
  }) {
    stories.clear();
    for (final post in posts) {
      post['attachments'] = <Json>[];
    }
  }
  final bool deferUpload;
  final bool deferPublish;
  final bool deferDelete;
  final pendingDelete = Completer<Json>();
  final pendingUpload = Completer<Json>();
  final pendingPublish = Completer<Json>();
  var uploads = 0;
  var publishes = 0;
  var deletes = 0;
  Json get uploaded => {
    'kind': 'image',
    'name': 'fixture.png',
    'url': 'data:image/png;base64,AA==',
  };
  Json get story => {
    'id': 9001,
    'author': user['username'],
    'text': 'Fixture story',
    'createdAt': DateTime.now().toIso8601String(),
    'expiresAt': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
  };

  @override
  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) {
    uploads++;
    return deferUpload ? pendingUpload.future : Future.value(uploaded);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'DELETE' && path == '/api/stories/9001') {
      deletes++;
      if (deferDelete) return pendingDelete.future;
      stories.removeWhere((item) => item['id'] == 9001);
      return Future.value(<String, dynamic>{});
    }
    if (method == 'POST' && path == '/api/stories') {
      publishes++;
      return deferPublish ? pendingPublish.future : Future.value(story);
    }
    return super.request(method, path, body);
  }
}

void main() {
  Future<void> mountFeed(WidgetTester tester, _StoryApi api) async {
    tester.view.physicalSize = const Size(390, 844);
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
            body: FeedScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<FeedStoryCreateSheet> open(WidgetTester tester, _StoryApi api) async {
    await mountFeed(tester, api);
    final create = find.byKey(const ValueKey('story-create-card'));
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create.hitTestable());
    await tester.pumpAndSettle();
    return tester.widget<FeedStoryCreateSheet>(
      find.byType(FeedStoryCreateSheet),
    );
  }

  PlatformFile media() => _StoryFile();

  testWidgets('current story editor can publish a text story', (tester) async {
    final api = _StoryApi();
    final sheet = await open(tester, api);
    final result = sheet.onCreateText('Fixture story', 'berry');
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(api.publishes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old story editor cannot submit text in a changed session', (
    tester,
  ) async {
    final api = _StoryApi();
    final sheet = await open(tester, api);
    api.generation++;
    final result = sheet.onCreateText('Fixture story', 'berry');
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(api.publishes, 0);
  });

  testWidgets('old story editor cannot start an upload in a changed session', (
    tester,
  ) async {
    final api = _StoryApi();
    final sheet = await open(tester, api);
    api.generation++;
    final result = sheet.onCreateMedia(media());
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(api.uploads, 0);
    expect(api.publishes, 0);
  });

  testWidgets('old text story response does not report current success', (
    tester,
  ) async {
    final api = _StoryApi(deferPublish: true);
    final sheet = await open(tester, api);
    final result = sheet.onCreateText('Fixture story', 'berry');
    await tester.pump();
    expect(api.publishes, 1);
    api.generation++;
    api.pendingPublish.complete(api.story);
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'upload completed after session change cannot feed a story publish',
    (tester) async {
      final api = _StoryApi(deferUpload: true);
      final sheet = await open(tester, api);
      final result = sheet.onCreateMedia(media());
      await tester.pump();
      await tester.pump();
      expect(api.uploads, 1);
      api.generation++;
      api.pendingUpload.complete(api.uploaded);
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(api.publishes, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('current story editor can publish media once', (tester) async {
    final api = _StoryApi();
    final sheet = await open(tester, api);
    final result = sheet.onCreateMedia(media());
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(api.uploads, 1);
    expect(api.publishes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('file read completed after session change cannot start upload', (
    tester,
  ) async {
    final api = _StoryApi();
    final sheet = await open(tester, api);
    final pendingBytes = Completer<Uint8List>();
    final result = sheet.onCreateMedia(_StoryFile(pendingBytes: pendingBytes));
    await tester.pump();
    expect(api.uploads, 0);
    api.generation++;
    pendingBytes.complete(Uint8List.fromList([137, 80, 78, 71]));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(api.uploads, 0);
    expect(api.publishes, 0);
    expect(tester.takeException(), isNull);
  });

  Future<FeedStoryViewer> openViewer(WidgetTester tester, _StoryApi api) async {
    api.stories.add(api.story);
    await mountFeed(tester, api);
    final card = find.byKey(ValueKey('story-group-${api.user['username']}'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card.hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final viewer = find.byType(FeedStoryViewer);
    final callbacks = tester.widget<FeedStoryViewer>(viewer);
    Navigator.of(tester.element(viewer)).pop();
    return callbacks;
  }

  final dialog = find.byType(AlertDialog);
  Future<void> confirmDelete(WidgetTester tester) async {
    final button = find.descendant(
      of: dialog,
      matching: find.byType(FilledButton),
    );
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('current story deletion completes after explicit confirmation', (
    tester,
  ) async {
    final api = _StoryApi();
    final viewer = await openViewer(tester, api);
    viewer.onDelete(api.story);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await confirmDelete(tester);
    expect(api.deletes, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'previous story viewer callback does not open a new confirmation',
    (tester) async {
      final api = _StoryApi();
      final viewer = await openViewer(tester, api);
      api.generation++;
      viewer.onDelete(api.story);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(api.deletes, 0);
    },
  );

  testWidgets('story confirmation is scoped to the visit that opened it', (
    tester,
  ) async {
    final api = _StoryApi();
    final viewer = await openViewer(tester, api);
    viewer.onDelete(api.story);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    api.generation++;
    await confirmDelete(tester);
    expect(api.deletes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late confirmed deletion does not mutate a different visit', (
    tester,
  ) async {
    final api = _StoryApi(deferDelete: true);
    final viewer = await openViewer(tester, api);
    viewer.onDelete(api.story);
    await tester.pumpAndSettle();
    await confirmDelete(tester);
    expect(api.deletes, 1);
    api.generation++;
    api.pendingDelete.complete({});
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('story-group-${api.user['username']}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
