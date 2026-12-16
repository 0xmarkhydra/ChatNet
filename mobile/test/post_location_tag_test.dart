import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/localization.dart';
import 'package:soco/public_post_location.dart';

List<Uri> captureMapLaunches(WidgetTester tester) {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final launches = <Uri>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      launches.add(Uri.parse((call.arguments as Map)['url'] as String));
      return true;
    }
    return null;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );
  return launches;
}

void main() {
  test('geocoded place retains unique area components like web', () {
    final data = {
      'locality': 'Cầu Giấy',
      'city': 'Hà Nội',
      'principalSubdivision': 'Hà Nội',
      'countryName': 'Việt Nam',
    };
    expect(locationPlaceName(data, 120), 'Cầu Giấy, Hà Nội, Việt Nam');
    expect(locationPlaceName(data, 60000), 'Hà Nội, Việt Nam');
  });

  testWidgets('named check-in has the same tag for restricted audiences', (
    tester,
  ) async {
    for (final visibility in ['friends', 'private']) {
      final post = <String, dynamic>{
        'visibility': visibility,
        'content': '📍 Hồ Hoàn Kiếm\nCaption',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PublicPostLocationLink(post: post)),
        ),
      );
      expect(find.text('Hồ Hoàn Kiếm'), findsOneWidget);
      expect(postContentWithoutLocation(post), 'Caption');
    }
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicPostLocationLink(
            post: {'visibility': 'private', 'content': 'Caption'},
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('post-location-name-link')), findsNothing);
  });
  testWidgets('public tag uses GPS name without approximation suffix', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicPostLocationLink(
            post: {
              'visibility': 'public',
              'content': 'Caption',
              'publishLocation': {
                'latitude': 21,
                'longitude': 105,
                'accuracy': 1200,
                'placeName': 'Hà Nội',
              },
            },
          ),
        ),
      ),
    );
    expect(find.text('Hà Nội'), findsOneWidget);
    expect(find.textContaining('gần đúng'), findsNothing);
  });
  testWidgets('public GPS opens its named area, not exact coordinates', (
    tester,
  ) async {
    final launches = captureMapLaunches(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicPostLocationLink(
            post: {
              'visibility': 'public',
              'content': 'Caption',
              'publishLocation': {
                'latitude': 21.123456,
                'longitude': 105.987654,
                'accuracy': 1200,
                'placeName': 'Hà Nội',
              },
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Hà Nội'));
    expect(launches.single.queryParameters['query'], 'Hà Nội');
  });
  testWidgets('unnamed GPS uses localized label and accuracy-based rounding', (
    tester,
  ) async {
    final launches = captureMapLaunches(tester);
    for (final (accuracy, query) in [
      (10000, '21.12,105.99'),
      (10001, '21.1,106.0'),
      (50000, '21.1,106.0'),
      (50001, '21,106'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PublicPostLocationLink(
              post: {
                'visibility': 'public',
                'content': 'Caption',
                'publishLocation': {
                  'latitude': 21.123456,
                  'longitude': 105.987654,
                  'accuracy': accuracy,
                },
              },
            ),
          ),
        ),
      );
      expect(find.text('Vị trí gần đúng'), findsOneWidget);
      expect(find.textContaining('21.123456'), findsNothing);
      expect(
        tester.widget<Tooltip>(find.byType(Tooltip)).message,
        isNot(contains('21.123456')),
      );
      await tester.tap(find.text('Vị trí gần đúng'));
      expect(launches.last.queryParameters['query'], query);
    }
  });
  testWidgets('public GPS and selected check-in remain separate links', (
    tester,
  ) async {
    final launches = captureMapLaunches(tester);
    const post = <String, dynamic>{
      'visibility': 'public',
      'content': '📍 Hồ Hoàn Kiếm [map:21.028511,105.852112]\nCaption',
      'publishLocation': {
        'latitude': 21.123456,
        'longitude': 105.987654,
        'accuracy': 1200,
        'placeName': 'Hà Nội',
      },
    };
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PublicPostLocationLink(post: post)),
      ),
    );
    expect(find.text('Hà Nội'), findsOneWidget);
    expect(find.text('Hồ Hoàn Kiếm'), findsOneWidget);
    expect(postContentWithoutLocation(post), 'Caption');
    await tester.tap(find.text('Hồ Hoàn Kiếm'));
    expect(launches.single.queryParameters['query'], '21.028511,105.852112');
  });
  testWidgets('invalid GPS does not hide a selected check-in', (tester) async {
    for (final badLatitude in [double.nan, 91.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PublicPostLocationLink(
              post: {
                'visibility': 'public',
                'content': '📍 Hồ Hoàn Kiếm\nCaption',
                'publishLocation': {
                  'latitude': badLatitude,
                  'longitude': 105.0,
                  'accuracy': 1000,
                },
              },
            ),
          ),
        ),
      );
      expect(find.text('Hồ Hoàn Kiếm'), findsOneWidget);
    }
  });
  testWidgets('unnamed GPS label follows the selected interface language', (
    tester,
  ) async {
    const labels = {
      'vi': 'Vị trí gần đúng',
      'en': 'Approximate location',
      'zh': '大致位置',
      'ja': 'おおよその位置',
      'ko': '대략적인 위치',
    };
    for (final entry in labels.entries) {
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {},
          child: const MaterialApp(
            home: Scaffold(
              body: PublicPostLocationLink(
                post: {
                  'visibility': 'public',
                  'content': 'Caption',
                  'publishLocation': {
                    'latitude': 21.123456,
                    'longitude': 105.987654,
                    'accuracy': 1200,
                  },
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text(entry.value), findsOneWidget);
    }
  });
  testWidgets('location links expose localized accessible actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const locales = {
      'vi': ('Vị trí từ thiết bị', 'Check-in tự chọn'),
      'en': ('Device location', 'Selected check-in'),
      'zh': ('设备定位', '自选签到地点'),
      'ja': ('端末の位置情報', '選択したチェックイン'),
      'ko': ('기기 위치', '직접 선택한 체크인'),
    };
    for (final entry in locales.entries) {
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {},
          child: const MaterialApp(
            home: Scaffold(
              body: PublicPostLocationLink(
                post: {
                  'visibility': 'public',
                  'content': '📍 Hồ Hoàn Kiếm\nCaption',
                  'publishLocation': {
                    'latitude': 21.123456,
                    'longitude': 105.987654,
                    'accuracy': 1200,
                  },
                },
              ),
            ),
          ),
        ),
      );
      final gps = tester.getSemantics(
        find.byKey(const ValueKey('post-location-name-link')),
      );
      final checkIn = tester.getSemantics(
        find.byKey(const ValueKey('post-location-checkin-link')),
      );
      expect(gps.label, contains(entry.value.$1));
      expect(gps.label, isNot(contains('21.123456')));
      expect(gps.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(checkIn.label, contains(entry.value.$2));
      expect(checkIn.label, contains('Hồ Hoàn Kiếm'));
      expect(checkIn.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    }
    handle.dispose();
  });
  testWidgets('private posts ignore GPS while retaining a pinned check-in', (
    tester,
  ) async {
    final launches = captureMapLaunches(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicPostLocationLink(
            post: {
              'visibility': 'private',
              'content': '📍 Hồ Hoàn Kiếm [map:21.028511,105.852112]\nCaption',
              'publishLocation': {
                'latitude': 21.123456,
                'longitude': 105.987654,
                'accuracy': 1200,
                'placeName': 'Hà Nội',
              },
            },
          ),
        ),
      ),
    );
    expect(find.text('Hà Nội'), findsNothing);
    await tester.tap(find.text('Hồ Hoàn Kiếm'));
    expect(launches.single.queryParameters['query'], '21.028511,105.852112');
  });
  testWidgets('location links have separate 44 pixel touch targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 130,
                child: PublicPostLocationLink(
                  post: {
                    'visibility': 'public',
                    'content': '📍 Hồ Hoàn Kiếm\nCaption',
                    'publishLocation': {
                      'latitude': 21.123456,
                      'longitude': 105.987654,
                      'accuracy': 1200,
                      'placeName': 'Hà Nội',
                    },
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final gps = tester.getRect(
        find.byKey(const ValueKey('post-location-name-link')),
      );
      final checkIn = tester.getRect(
        find.byKey(const ValueKey('post-location-checkin-link')),
      );
      expect(gps.width, greaterThanOrEqualTo(44));
      expect(gps.height, greaterThanOrEqualTo(44));
      expect(checkIn.width, greaterThanOrEqualTo(44));
      expect(checkIn.height, greaterThanOrEqualTo(44));
      expect(gps.overlaps(checkIn), isFalse);
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets(
    'pin icon is outside the link and long labels fit a narrow header',
    (tester) async {
      final name = List.filled(12, 'Đường Nguyễn Văn Huyên').join(', ');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 130,
                child: PublicPostLocationLink(
                  post: {
                    'visibility': 'friends',
                    'content': '📍 $name [map:21.03,105.85]',
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final link = find.byKey(const ValueKey('post-location-name-link'));
      expect(link, findsOneWidget);
      expect(
        find.descendant(
          of: link,
          matching: find.byIcon(Icons.location_on_outlined),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.location_on_outlined), findsOneWidget);
      expect(find.text(name), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
