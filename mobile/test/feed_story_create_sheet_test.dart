import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/feed_story_create_sheet.dart';
import 'package:soco/localization.dart';

void main() {
  for (final (width, scale, locale, title) in [
    (390.0, 1.0, 'vi', 'Tạo tin 24h'),
    (320.0, 1.6, 'en', 'Create a story'),
  ]) {
    testWidgets('FD-06 choice layout at $width px, scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var publishes = 0;
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
              ),
              child: child!,
            ),
            home: FeedStoryCreateSheet(
              onCreateMedia: (_) async { publishes++; return false; },
              onCreateText: (_, _) async { publishes++; return false; },
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      final media = find.byKey(const ValueKey('story-media-choice'));
      final text = find.byKey(const ValueKey('story-text-choice'));
      expect(tester.getSize(media).width, greaterThanOrEqualTo(44));
      final h = tester.getSize(text).height;
      expect(h, inInclusiveRange(82, 141));
      if (scale == 1.0) expect(h, 82);
      await tester.tap(text);
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('story-text-input'));
      expect(input, findsOneWidget);
      await tester.enterText(input, 'Fixture draft, not posted');
      await tester.pumpAndSettle();
      final action = find.byKey(const ValueKey('story-text-publish'));
      expect(
        find.ancestor(of: action, matching: find.byType(OverflowBar)),
        findsOneWidget,
      );
      expect(publishes, 0);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (locale, hint, counter, color, action, pending, failure) in [
    (
      'en',
      'Tap to enter text',
      '3 / 200 characters',
      'Teal',
      'Share story',
      'Sharing…',
      'Could not share the story. Your draft was kept.',
    ),
    ('zh', '点按输入文字', '3 / 200 字', '青绿色', '分享动态', '正在分享…', '无法分享动态，草稿已保留。'),
    (
      'ja',
      'タップして文字を入力',
      '3 / 200 文字',
      'ティール',
      'ストーリーをシェア',
      'シェア中…',
      'ストーリーをシェアできませんでした。下書きは保持されました。',
    ),
    (
      'ko',
      '탭하여 텍스트 입력',
      '3 / 200자',
      '청록색',
      '스토리 공유',
      '공유 중…',
      '스토리를 공유하지 못했습니다. 초안은 유지됩니다.',
    ),
  ]) {
    testWidgets('story editor copy follows $locale', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final result = Completer<bool>();
        final attempts = <(String, String)>[];
        await tester.pumpWidget(
          UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: FeedStoryCreateSheet(
                onCreateMedia: (_) async => false,
                onCreateText: (draft, background) {
                  attempts.add((draft, background));
                  return result.future;
                },
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('story-text-choice')));
        await tester.pumpAndSettle();
        expect(find.text(hint), findsOneWidget);
        expect(find.bySemanticsLabel(color), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('story-color-teal')));
        final button = find.byKey(const ValueKey('story-text-publish'));
        expect(tester.widget<FilledButton>(button).onPressed, isNull);
        await tester.enterText(
          find.byKey(const ValueKey('story-text-input')),
          '  abc  ',
        );
        await tester.pumpAndSettle();
        expect(find.text(counter), findsOneWidget);
        expect(find.text(action), findsOneWidget);
        await tester.tap(button);
        await tester.pump();
        expect(find.text(pending), findsOneWidget);
        expect(attempts, [('abc', 'teal')]);
        result.complete(false);
        await tester.pumpAndSettle();
        expect(find.text('  abc  '), findsOneWidget);
        expect(find.text(failure), findsOneWidget);
        expect(attempts, hasLength(1));
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  for (final (locale, title, media, text, editor, back) in [
    (
      'vi',
      'Tạo tin 24h',
      'Ảnh / video',
      'Tin chữ',
      'Tin văn bản',
      'Quay lại chọn loại tin',
    ),
    (
      'en',
      'Create a story',
      'Photo / Video',
      'Text story',
      'Text story editor',
      'Back to story types',
    ),
    ('zh', '创建限时动态', '照片 / 视频', '文字动态', '编辑文字动态', '返回动态类型'),
    ('ja', 'ストーリーを作成', '写真 / 動画', 'テキストストーリー', 'テキストを編集', 'ストーリーの種類に戻る'),
    ('ko', '스토리 만들기', '사진 / 동영상', '텍스트 스토리', '텍스트 스토리 편집', '스토리 종류 선택으로 돌아가기'),
  ]) {
    testWidgets('story choices follow $locale', (tester) async {
      var publishes = 0;
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            home: FeedStoryCreateSheet(
              onCreateMedia: (_) async {
                publishes++;
                return false;
              },
              onCreateText: (_, _) async {
                publishes++;
                return false;
              },
            ),
          ),
        ),
      );
      final choice = find.byKey(const ValueKey('story-text-choice'));
      expect(find.text(title), findsOneWidget);
      expect(find.text(media), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(find.text(editor), findsOneWidget);
      expect(find.byTooltip(back), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-back-to-choice')));
      await tester.pumpAndSettle();
      expect(choice, findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(publishes, 0);
      expect(tester.takeException(), isNull);
    });
  }

  group('Story media validation', () {
    test('accepts supported photo and video', () {
      expect(validateStoryMedia('photo.PNG', 1024), isNull);
      expect(validateStoryMedia('video.mp4', 150 * 1024 * 1024), isNull);
    });

    test('rejects unsupported and oversized media', () {
      expect(validateStoryMedia('bad.svg', 123), isNotNull);
      expect(validateStoryMedia('zero.jpg', 0), isNotNull);
      expect(
        validateStoryMedia('big.jpg', 20 * 1024 * 1024 + 1),
        contains('20 MB'),
      );
      expect(
        validateStoryMedia('big.mov', 150 * 1024 * 1024 + 1),
        contains('150 MB'),
      );
    });
  });

  testWidgets('going back from text story never publishes it', (tester) async {
    var publishes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedStoryCreateSheet(
            onCreateMedia: (_) async => false,
            onCreateText: (_, _) async {
              publishes++;
              return false;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('story-text-choice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-input')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('story-text-input')),
      'Bản nháp',
    );
    await tester.tap(find.byKey(const ValueKey('story-back-to-choice')));
    await tester.pumpAndSettle();

    expect(publishes, 0);
    expect(find.byKey(const ValueKey('story-media-choice')), findsOneWidget);
  });
}
