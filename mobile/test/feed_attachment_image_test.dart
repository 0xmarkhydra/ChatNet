import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/features/feed/presentation/widgets/feed_attachment_image.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';

void main() {
  test('preserves signed URLs and resolves API-relative paths', () {
    const signed =
        'https://bucket.example.com/photo.jpg?X-Amz-Signature=a%2Bb&X-Amz-Expires=3600';
    expect(feedAttachmentImageUrl(signed), signed);
    expect(
      feedAttachmentImageUrl('/api/media/photo.jpg'),
      Uri.parse(Api.baseUrl).resolve('/api/media/photo.jpg').toString(),
    );
    expect(feedAttachmentImageUrl(''), '');
  });

  testWidgets('feed renders both ordinary and original repost attachments', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    final original = {...api.posts.first};
    const signed =
        'https://bucket.example.com/original.jpg?X-Amz-Signature=abc';
    final attachments = [
      {'kind': 'image', 'name': 'Photo', 'url': signed},
    ];
    api.posts
      ..clear()
      ..addAll([
        {
          ...original,
          'id': 2,
          'repostKind': 'quote',
          'content': 'Repost',
          'attachments': [],
          'originalPost': {...original, 'attachments': attachments},
        },
        {...original, 'attachments': attachments},
      ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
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
    final originalImage = find.descendant(
      of: find.byKey(const ValueKey('feed-original-post-2')),
      matching: find.byType(FeedAttachmentImage),
    );
    await tester.scrollUntilVisible(
      originalImage,
      150,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(originalImage, findsOneWidget);
    final directImage = find.descendant(
      of: find.byKey(const ValueKey('feed-post-1')),
      matching: find.byType(FeedAttachmentImage),
    );
    await tester.scrollUntilVisible(
      directImage,
      150,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(directImage, findsOneWidget);
    expect(
      tester.widget<FeedAttachmentImage>(directImage).attachment['url'],
      signed,
    );
  });
}
