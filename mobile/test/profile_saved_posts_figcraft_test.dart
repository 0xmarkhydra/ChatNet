import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/feed_attachment_image.dart';
import 'package:soco/presentation/profile_timeline.dart';

class _PostsApi extends DemoApi {
  _PostsApi({this.includeMedia = false});

  final bool includeMedia;
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add('$method $path');
    return [
      {
        'id': 401,
        'author': 'fixture',
        'authorDisplayName': 'Fixture Author',
        'content': 'Bài viết đã lưu để đọc lại',
        'createdAt': '2026-12-19T00:00:00Z',
        if (includeMedia)
          'attachments': [
            {'kind': 'video', 'url': 'https://fixture.invalid/video.mp4'},
            {'kind': 'image', 'url': 'https://fixture.invalid/photo.png'},
          ],
      },
    ];
  }
}

Future<void> _open(
  WidgetTester tester,
  _PostsApi api, {
  required bool savedOnly,
  required double width,
  required double scale,
  required ValueChanged<int> onOpen,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ProfileTimeline(
            api: api,
            savedOnly: savedOnly,
            username: 'reader',
            displayName: 'Reader',
            bio: '',
            city: '',
            email: '',
            onOpenPost: onOpen,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.6)]) {
    testWidgets('FD-10 saved item opens real id at $width px', (tester) async {
      final api = _PostsApi();
      final opened = <int>[];
      await _open(
        tester,
        api,
        savedOnly: true,
        width: width,
        scale: scale,
        onOpen: opened.add,
      );
      expect(api.requests, ['GET /api/posts?scope=saved&limit=15']);
      final row = find.byKey(const ValueKey('profile-post-401'));
      final image = find.byKey(const ValueKey('saved-post-thumbnail-401'));
      expect(tester.getSize(image), const Size.square(54));
      expect(
        find.descendant(of: row, matching: find.text('Fixture Author')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text('Bài viết đã lưu để đọc lại'),
        ),
        findsOneWidget,
      );
      await tester.tap(row);
      expect(opened, [401]);
    });
  }

  testWidgets('FD-10 previews the first available image, not a video URL', (
    tester,
  ) async {
    await _open(
      tester,
      _PostsApi(includeMedia: true),
      savedOnly: true,
      width: 390,
      scale: 1,
      onOpen: (_) {},
    );
    final thumb = find.byKey(const ValueKey('saved-post-thumbnail-401'));
    final preview = tester.widget<FeedAttachmentImage>(
      find.descendant(of: thumb, matching: find.byType(FeedAttachmentImage)),
    );
    expect(preview.attachment['url'], 'https://fixture.invalid/photo.png');
    expect(preview.fit, BoxFit.cover);
  });

  testWidgets('FD-10 leaves the regular profile timeline on full cards', (
    tester,
  ) async {
    final api = _PostsApi();
    await _open(
      tester,
      api,
      savedOnly: false,
      width: 390,
      scale: 1,
      onOpen: (_) {},
    );
    expect(api.requests, ['GET /api/posts?scope=mine&limit=15']);
    expect(
      find.byKey(const ValueKey('saved-post-thumbnail-401')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('profile-post-401')), findsOneWidget);
  });
}
