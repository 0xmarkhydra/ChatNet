import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';

class _PostApi extends DemoApi {
  final published = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/posts' && body != null) {
      published.add(Map<String, dynamic>.of(body));
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'DM-15 OLED composer keeps the draft on cancel without publishing',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '1'});
      addTearDown(() {
        FlutterSecureStorage.setMockInitialValues({});
        appearanceNotifier.value = SocoAppearance.light;
        darkModeNotifier.value = false;
      });
      final api = _PostApi();
      await tester.pumpWidget(SocoApp(api: api, oledPreview: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pumpAndSettle();
      final launcher = find.byKey(const ValueKey('feed-composer-open'));
      final launcherSurface = tester.widget<Container>(
        find.byKey(const ValueKey('feed-composer-launcher-surface')),
      );
      expect(
        (launcherSurface.decoration! as BoxDecoration).color,
        SocoDarkColors.surface,
      );
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const ValueKey('feed-timeline-canvas')),
            )
            .color,
        SocoDarkColors.canvas,
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('feed-composer-publish')),
      );
      expect(
        button.style?.backgroundColor?.resolve({}),
        SocoDarkColors.primary,
      );
      await tester.tap(launcher.hitTestable());
      await tester.pumpAndSettle();
      final canvas = tester.widget<Scaffold>(
        find.byKey(const ValueKey('feed-compose-canvas')),
      );
      final tools = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('feed-compose-media-tools')),
      );
      expect(canvas.backgroundColor, SocoDarkColors.canvas);
      expect(tools.color, SocoDarkColors.surface);
      final draft = find.byKey(const ValueKey('feed-post-compose-input'));
      await tester.ensureVisible(draft);
      await tester.enterText(draft, 'OLED fixture draft');
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey('feed-post-compose-next'));
      expect(tester.getSize(next).height, greaterThanOrEqualTo(44));
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(api.published, isEmpty);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(draft).controller!.text,
        'OLED fixture draft',
      );
      expect(api.published, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  for (final (locale, nextLabel, confirmLabel, backLabel) in [
    ('vi', 'Tiếp', 'Chia sẻ bài viết?', 'Quay lại'),
    ('en', 'Next', 'Share post?', 'Go back'),
    ('zh', '下一步', '分享帖子？', '返回'),
    ('ja', '次へ', '投稿を共有しますか？', '戻る'),
    ('ko', '다음', '게시물을 공유할까요?', '돌아가기'),
  ]) {
    testWidgets('FD-05 post confirmation copy is localized in $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final api = _PostApi()..preferences['appLocale'] = locale;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('feed-composer-open')).hitTestable(),
      );
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('feed-post-compose-input'));
      await tester.enterText(input, 'fixture draft only');
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey('feed-post-compose-next'));
      expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
      expect(
        find.descendant(of: next, matching: find.text(nextLabel)),
        findsOneWidget,
      );
      await tester.tap(next);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(find.text(confirmLabel), findsOneWidget);
      final notice = find.descendant(
        of: dialog,
        matching: find.textContaining('BigDataCloud'),
      );
      expect(notice, findsOneWidget);
      expect(tester.widget<Text>(notice).data, contains('10'));
      expect(api.published, isEmpty);
      await tester.tap(
        find.descendant(of: dialog, matching: find.text(backLabel)),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(input).controller!.text,
        'fixture draft only',
      );
      expect(api.published, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
    });
  }

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.35)]) {
    testWidgets('FD-05 composer keeps draft and confirmation at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      dispatcher.textScaleFactorTestValue = scale;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _PostApi();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pumpAndSettle();

      final open = find.byKey(const ValueKey('feed-composer-open'));
      final text = find.byKey(const ValueKey('feed-post-compose-input'));
      final next = find.byKey(const ValueKey('feed-post-compose-next'));
      await tester.tap(open.hitTestable());
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(text);
      expect(field.maxLength, 5000);
      expect(field.minLines, 5);
      expect(tester.getSize(next).height, greaterThanOrEqualTo(44));
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      expect(
        find.ancestor(of: next, matching: find.byType(AppBar)),
        findsOneWidget,
      );
      const draft = 'Bài viết thử giao diện';
      await tester.ensureVisible(text);
      await tester.enterText(text, draft);
      await tester.pumpAndSettle();
      final audience = find.byKey(const ValueKey('feed-post-compose-audience'));
      await tester.tap(audience);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉ mình tôi').last);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Chia sẻ bài viết?'), findsOneWidget);
      expect(api.published, isEmpty);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(text).controller!.text, draft);
      expect(api.published, isEmpty);

      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      await tester.tap(open.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(text).controller!.text, draft);
      await tester.tap(next);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Đăng'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.published.single['content'], draft);
      expect(api.published.single['visibility'], 'private');
      expect(api.published.single.containsKey('publishLocation'), isFalse);
      expect(text, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}
