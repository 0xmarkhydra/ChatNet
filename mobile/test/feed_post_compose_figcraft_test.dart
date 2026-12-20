import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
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
      final input = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.maxLength == 5000,
      );
      await tester.enterText(input, 'fixture draft only');
      await tester.pumpAndSettle();
      final next = find.widgetWithText(FilledButton, nextLabel);
      expect(
        next,
        findsOneWidget,
        reason: 'localized composer action before confirmation',
      );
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
      final text = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.maxLength == 5000,
      );
      final next = find.widgetWithText(FilledButton, 'Tiếp');
      await tester.tap(open.hitTestable());
      await tester.pumpAndSettle();
      final nextKey = find.byKey(const ValueKey('feed-post-compose-next'));
      expect(
        find.descendant(of: find.byType(AppBar), matching: nextKey),
        findsOneWidget,
        reason: 'the primary action stays in the composer header',
      );
      expect(find.byKey(const ValueKey('feed-post-compose-input')), findsOneWidget);
      final field = tester.widget<TextField>(text);
      expect(field.maxLength, 5000);
      expect(field.minLines, 5);
      expect(tester.getSize(next).height, greaterThanOrEqualTo(44));
      expect(tester.widget<FilledButton>(next).onPressed, isNull);
      expect(next.hitTestable(), findsOneWidget);
      const draft = 'Bài viết thử giao diện';
      await tester.ensureVisible(text);
      await tester.enterText(text, draft);
      await tester.pumpAndSettle();
      final audience = find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuButton<String> &&
            const {
              'public',
              'friends',
              'private',
            }.contains(widget.initialValue),
      );
      expect(find.byKey(const ValueKey('feed-post-compose-audience')), findsOneWidget);
      expect(tester.getSize(audience).height, greaterThanOrEqualTo(44));
      await tester.tap(audience);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chỉ mình tôi').last);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Chia sẻ bài viết?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('BigDataCloud'),
        ),
        findsNothing,
      );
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
