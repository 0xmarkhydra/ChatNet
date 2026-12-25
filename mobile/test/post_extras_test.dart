import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/utils/post_extras.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/post_extras_view.dart';
import 'package:soco/localization.dart';
import 'package:soco/public_post_location.dart';

const webPost =
    '📍 Hội An\n👥 Cùng với @linh, @minh\n😊 Đang cảm thấy vui vẻ\n'
    '🧳 Hội An 6 ngày · Hội An · 2026-12-12–2026-12-17 · 🤝\n⭐ 4.5/5\n'
    '💡 Đi sớm trước 8 giờ\nPhố cổ đẹp lắm';

void main() {
  test('reads the lines the web composer writes', () {
    final extras = PostExtras.parse(webPost);
    expect(extras.caption, 'Phố cổ đẹp lắm');
    expect(extras.location, 'Hội An');
    expect(extras.taggedUsernames, ['linh', 'minh']);
    expect(extras.feelingId, 'happy');
    expect(extras.rating, '4.5');
    expect(extras.tip, 'Đi sớm trước 8 giờ');
    expect(extras.trip!.title, 'Hội An 6 ngày');
    expect(extras.trip!.destination, 'Hội An');
    expect(extras.trip!.days, 6);
    expect(extras.trip!.lookingForCompanion, isTrue);
    expect(extras.trip!.status(DateTime(2026, 12, 11)), TripStatus.upcoming);
    expect(extras.trip!.status(DateTime(2026, 12, 17)), TripStatus.ongoing);
    expect(extras.trip!.status(DateTime(2026, 12, 18)), TripStatus.past);
  });

  test('leaves ordinary text alone and keeps extras for editing', () {
    for (final text in ['  Xin chào\n🧳 giữa bài ', '⭐ 9/5\nabc', '']) {
      expect(PostExtras.parse(text).caption, text);
      expect(PostExtras.parse(text).headerLines, isEmpty);
    }
    final extras = PostExtras.parse('📍 Huế\n💸 100k\n⭐ 3\nNội dung');
    expect(extras.headerLines, ['💸 100k', '⭐ 3']);
    expect(extras.caption, 'Nội dung');
    expect(PostTrip.parse('Đà Lạt · 2026-12-17–2026-12-12')!.days, 0);
    expect(postPreviewText('🧳 Đà Lạt\n'), 'Đà Lạt');
    expect(postPreviewText(webPost), 'Phố cổ đẹp lắm');
  });

  test('post body drops the raw lines', () {
    expect(postContentWithoutLocation({'content': webPost}), 'Phố cổ đẹp lắm');
    expect(
      postContentWithoutLocation({
        'content': webPost,
        'visibility': 'public',
        'publishLocation': {'latitude': 1, 'longitude': 2},
      }),
      '📍 Hội An\nPhố cổ đẹp lắm',
    );
  });

  for (final (locale, companion, start) in [
    ('vi', 'Đang tìm bạn đồng hành', '31/1/2099'),
    ('en', 'Looking for travel companions', '1/31/2099'),
    ('zh', '正在寻找旅伴', '2099/1/31'),
    ('ja', '旅の仲間を募集中', '2099/1/31'),
    ('ko', '동행을 찾는 중', '2099. 1. 31.'),
  ]) {
    testWidgets('extras render in $locale at 320 wide, dark', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          locale: Locale(locale),
          supportedLocales: [Locale(locale)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: UiTranslations(
            locale: locale,
            messages: const {},
            child: const Scaffold(
              body: PostExtrasView(
                content:
                    '🧳 Chuyến đi · Huế · 2099-01-31–2099-02-01 · 🤝\n'
                    '⭐ 4/5\n💡 Ghé sớm',
              ),
            ),
          ),
        ),
      );
      expect(find.text(companion), findsOneWidget);
      expect(find.textContaining('$start – '), findsOneWidget);
      expect(find.byKey(const ValueKey('post-rating')), findsOneWidget);
      expect(find.byKey(const ValueKey('post-tip')), findsOneWidget);
      expect(find.textContaining('feed.'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('feed shows the trip card instead of raw lines', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    api.posts.first['content'] = webPost;
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    for (var step = 0; step < 15; step++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const ValueKey('post-trip')), findsOneWidget);
    expect(find.textContaining('🧳'), findsNothing);
    expect(find.textContaining('💡'), findsNothing);
    expect(find.textContaining('⭐'), findsNothing);
  });
}
