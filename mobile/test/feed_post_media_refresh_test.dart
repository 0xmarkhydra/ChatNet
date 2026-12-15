import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_media.dart';

const _old = 'https://cdn.example.invalid/photo?signature=expired';
const _fresh = 'https://cdn.example.invalid/photo?signature=fresh';

Widget _post(String? url, {String ref = 'feed/photo'}) => MaterialApp(
  home: Scaffold(
    body: FeedPostMedia(
      items: [
        {'kind': 'image', 'storageRef': ref, 'url': url},
      ],
    ),
  ),
);

void _cacheImage(String url) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(Colors.green, ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(1, 1);
  picture.dispose();
  PaintingBinding.instance.imageCache.putIfAbsent(
    NetworkImage(url),
    () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: image))),
  );
  addTearDown(
    () => PaintingBinding.instance.imageCache.evict(NetworkImage(url)),
  );
}

void main() {
  testWidgets('a refreshed URL recovers an already failed image', (
    tester,
  ) async {
    _cacheImage(_fresh);
    await tester.pumpWidget(_post(_old));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    await tester.pumpWidget(_post(_fresh));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
  });

  testWidgets('rotating a healthy image URL keeps the existing image', (
    tester,
  ) async {
    _cacheImage(_old);
    await tester.pumpWidget(_post(_old));
    await tester.pumpAndSettle();
    final original = tester.widget<RawImage>(find.byType(RawImage)).image;
    expect(original, isNotNull);

    await tester.pumpWidget(_post(_fresh));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RawImage>(find.byType(RawImage)).image,
      same(original),
    );
  });
  testWidgets('an invalid rotation does not block a later valid URL', (
    tester,
  ) async {
    _cacheImage(_fresh);
    await tester.pumpWidget(_post(_old));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    await tester.pumpWidget(_post('file:///not-an-image'));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    await tester.pumpWidget(_post(_fresh));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('an old failure does not survive changing the storage ref', (
    tester,
  ) async {
    _cacheImage(_fresh);
    await tester.pumpWidget(_post(_old));
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    await tester.pumpWidget(_post(_fresh, ref: 'feed/replacement'));
    await tester.pumpAndSettle();
    final replacement = tester.widget<RawImage>(find.byType(RawImage)).image;
    expect(replacement, isNotNull);
    await tester.pumpWidget(_post(_old, ref: 'feed/replacement'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RawImage>(find.byType(RawImage)).image,
      same(replacement),
    );
  });
}
