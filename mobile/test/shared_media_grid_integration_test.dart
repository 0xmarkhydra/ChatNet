import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/group_tools.dart';
import 'package:soco/media_viewer.dart';

class _GalleryFixture extends DemoApi {
  final requests = <Uri>[];
  static const imageUrl = 'https://fixture.invalid/first.png';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '61');
    expect(uri.queryParameters['kind'], 'media');
    requests.add(uri);
    return {
      'items': [
        {
          'attachments': [
            {'kind': 'image', 'url': imageUrl},
            {'kind': 'video', 'url': 'https://fixture.invalid/video.mp4'},
            {'kind': 'image', 'url': 'https://fixture.invalid/third.png'},
            {'kind': 'image', 'url': 'https://fixture.invalid/fourth.png'},
          ],
        },
      ],
    };
  }
}

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('CH-06c gallery fits the FigCraft grid at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _GalleryFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showSharedContent(context, api, {'id': 22}, channelId: 61),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final tiles = find.descendant(
        of: find.byType(GridView),
        matching: find.byType(InkWell),
      );
      expect(tiles, findsNWidgets(4));
      final first = tester.getRect(tiles.at(0));
      final second = tester.getRect(tiles.at(1));
      final third = tester.getRect(tiles.at(2));
      final fourth = tester.getRect(tiles.at(3));
      expect(first.top, second.top);
      expect(first.top, third.top);
      expect(second.left - first.right, closeTo(6, .01));
      expect(third.left - second.right, closeTo(6, .01));
      expect(fourth.left, first.left);
      expect(fourth.top - first.bottom, closeTo(6, .01));
      expect(first.width / first.height, closeTo(115 / 102, .01));
      expect(first.height, greaterThanOrEqualTo(44));
      final badge = find.descendant(
        of: tiles.at(1),
        matching: find.byType(AppIcon),
      );
      expect(tester.widget<AppIcon>(badge).icon, LucideIcons.play);
      final badgeRect = tester.getRect(badge);
      expect(badgeRect.center.dx, greaterThan(second.center.dx));
      expect(badgeRect.center.dy, greaterThan(second.center.dy));
      await tester.tap(tiles.at(0));
      await tester.pumpAndSettle();
      final viewer = tester.widget<AttachmentView>(find.byType(AttachmentView));
      expect(viewer.attachment['url'], _GalleryFixture.imageUrl);
      expect(api.requests, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }
}
