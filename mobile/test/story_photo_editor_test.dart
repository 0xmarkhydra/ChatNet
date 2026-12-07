import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/story/story.dart';

void main() {
  test('text layer transform is immutable', () {
    const original = StoryTextLayer('hello');
    final edited = original.copyWith(
      center: const Offset(100, 200),
      scale: 2,
      color: Colors.black,
    );
    expect(original.center, const Offset(360, 640));
    expect(original.color, Colors.white);
    expect(edited.center, const Offset(100, 200));
    expect(edited.scale, 2);
    expect(edited.text, 'hello');
  });

  testWidgets('photo editor exports a 720 by 1280 PNG and keeps layers', (
    tester,
  ) async {
    final source = await tester.runAsync<Uint8List>(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(16, 16);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final result = bytes!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      return result;
    });
    EditedStoryPhoto? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<EditedStoryPhoto>(
                MaterialPageRoute(
                  builder: (_) => StoryPhotoEditorScreen(
                    original: source!,
                    initialLayers: const [StoryTextLayer('Hello')],
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.runAsync(() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await tester.pump();
    });
    final save = find.widgetWithText(TextButton, 'Lưu thay đổi');
    for (
      var i = 0;
      i < 30 &&
          (save.evaluate().isEmpty ||
              tester.widget<TextButton>(save).onPressed == null);
      i++
    ) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(save, findsOneWidget);
    expect(tester.widget<TextButton>(save).onPressed, isNotNull);
    await tester.runAsync(() async {
      await tester.tap(save);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
    });
    for (var i = 0; i < 40 && result == null; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(result?.layers.single.text, 'Hello');
    expect(result?.bytes, isNotNull);
    final dimensions = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(result!.bytes);
      final frame = await codec.getNextFrame();
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
      codec.dispose();
      return size;
    });
    expect(dimensions, const Size(720, 1280));
  });
}
