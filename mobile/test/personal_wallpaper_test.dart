import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/data/chat_wallpaper_prefs.dart';
import 'package:soco/features/chat/presentation/personal_wallpaper_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

// Minimal valid 1x1 transparent PNG.
final _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('DS-009 ChatPhotoWallpaper encodes, decodes and clamps dim/blur', () {
    final encoded = ChatPhotoWallpaper(
      bytes: _samplePng,
      dim: 0.95,
      blur: 15,
    ).encode();
    final decoded = ChatPhotoWallpaper.decode(encoded);
    expect(decoded, isNotNull);
    expect(decoded!.dim, 0.8);
    expect(decoded.blur, 10.0);
    expect(decoded.bytes, _samplePng);
    expect(ChatPhotoWallpaper.decode('not-json'), isNull);
  });

  testWidgets('DS-009 screen picks photo, adjusts dim/blur and saves locally', (
    tester,
  ) async {
    final api = DemoApi();
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: PersonalWallpaperScreen(
            api: api,
            conversationId: 42,
            pickImageBytes: () async => _samplePng,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('wallpaper-pick-photo')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('wallpaper-apply-room')),
      120,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('wallpaper-apply-room')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('wallpaper-apply-room')));
    await tester.pumpAndSettle();

    final saved = await loadPhotoWallpaper(api, conversationId: 42);
    expect(saved, isNotNull);
    expect(saved!.bytes, _samplePng);
    expect(saved.dim, ChatPhotoWallpaper.defaultDim);
    expect(saved.blur, ChatPhotoWallpaper.defaultBlur);
  });

  testWidgets('DS-009 rejects images larger than 10MB', (tester) async {
    final api = DemoApi();
    final oversized = Uint8List(ChatPhotoWallpaper.maxBytes + 1);
    await tester.pumpWidget(
      UiTranslations(
        messages: uiSourceMessages,
        locale: 'en',
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: PersonalWallpaperScreen(
            api: api,
            pickImageBytes: () async => oversized,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('wallpaper-pick-photo')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('wallpaper-fallback-note')),
      120,
    );
    expect(
      find.byKey(const ValueKey('wallpaper-fallback-note')),
      findsOneWidget,
    );
    expect(await loadPhotoWallpaper(api), isNull);
  });
}
