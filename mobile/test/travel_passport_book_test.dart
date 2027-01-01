import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/travel/travel.dart' show TravelHubScreen;
import 'package:soco/localization.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/data/country_stamps.dart';
import 'package:soco/features/profile/data/travel_passport_themes.dart';
import 'package:soco/features/profile/models/passport_book.dart';
import 'package:soco/features/profile/presentation/screens/travel_passport_book_screen.dart';
import 'package:soco/features/profile/presentation/travel_passport_summary_screen.dart';
import 'package:soco/features/profile/presentation/widgets/passport_desk.dart';

const _response = <String, dynamic>{
  'isOwner': true,
  'geographyStatus': 'ready',
  'provincesVisited': 7,
  'provincesTotal': 34,
  'countriesCount': 3,
  'tripsCount': 2,
  'provinces': [
    {'code': '01', 'firstVisitedAt': '2026-01-12T00:00:00Z'},
    {'code': '48', 'firstVisitedAt': '2026-02-12T00:00:00Z'},
    {'code': '46', 'firstVisitedAt': '2026-03-12T00:00:00Z'},
    {'code': '68', 'firstVisitedAt': '2026-04-12T00:00:00Z'},
    {'code': '56', 'firstVisitedAt': '2026-05-12T00:00:00Z'},
    {'code': '22', 'firstVisitedAt': '2026-06-12T00:00:00Z'},
    {'code': '79', 'firstVisitedAt': '2026-07-12T00:00:00Z'},
  ],
  'countries': [
    {'code': 'VN', 'firstVisitedAt': '2026-01-12T00:00:00Z'},
    {'code': 'JP', 'firstVisitedAt': '2026-05-20T00:00:00Z'},
    {'code': 'KR', 'firstVisitedAt': '2026-08-20T00:00:00Z'},
  ],
};

class _PassportApi extends DemoApi {
  int calls = 0;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls++;
    return _response;
  }
}

final _shots = Platform.environment['PASSPORT_SHOTS'];

/// Saves the current frame when PASSPORT_SHOTS names a directory.
Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  final scene = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  await tester.runAsync(() async {
    final image = await scene.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool still = false,
  Map<String, dynamic> response = _response,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The shared test setup turns motion off.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: still);
  final api = _PassportApi();
  addTearDown(api.dispose);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Be Vietnam Pro'),
        home: TravelPassportBookScreen(
          api: api,
          book: PassportBook.fromResponse(response),
          travelHubBuilder: (_) => TravelHubScreen(api: api),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

final _cover = find.byKey(const ValueKey('passport-cover'));
final _next = find.byKey(const ValueKey('passportNext'));

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<IconButton>(button).onPressed != null;

Future<void> _wait(WidgetTester tester, [int milliseconds = 1300]) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    if (_shots == null) return;
    for (final (family, files) in [
      (
        'Be Vietnam Pro',
        Directory('assets/fonts').listSync().whereType<File>().where(
          (file) => file.path.endsWith('.ttf'),
        ),
      ),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
      await loader.load();
    }
  });

  testWidgets('every province has a stamp drawing', (tester) async {
    for (final theme in kTravelPassportThemes.skip(1)) {
      final drawing = await rootBundle.loadString(theme.stampPath!);
      expect(drawing, contains('<title>${theme.name}</title>'));
    }
  });

  testWidgets('every listed country has a stamp drawing', (tester) async {
    final files = Directory('assets/travel/stamps/world').listSync();
    expect(files, hasLength(195));
    for (final file in files) {
      final code = file.uri.pathSegments.last.split('.').first;
      await rootBundle.loadString(countryStampPath(code)!);
    }
    expect(countryStampPath('HK'), isNull);
  });

  test('a turning page starts and ends flat and stays above the book', () {
    for (var step = 0; step <= 50; step++) {
      final slices = leafSlices(step / 50, 300, 12);
      for (final slice in slices) {
        expect(slice.z, greaterThanOrEqualTo(-1e-6));
        expect(slice.angle, inInclusiveRange(-1e-6, math.pi + 1e-6));
      }
      if (step == 0) expect(slices.last.x, closeTo(275, .01));
      if (step == 50) expect(slices.last.x, closeTo(-275, .01));
    }
  });

  testWidgets('drag turns the closed book, then it returns and opens', (
    tester,
  ) async {
    await _open(tester);
    await _shot(tester, '01-closed');
    final home = tester.getCenter(_cover);
    final gesture = await tester.startGesture(home);
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(12, 8));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _shot(tester, '02-tumble');
    await gesture.up();
    await _wait(tester);
    expect(tester.getCenter(_cover).dx, closeTo(home.dx, .5));
    expect(
      _enabled(tester, find.byKey(const ValueKey('passportPrevious'))),
      isFalse,
    );

    await tester.tap(_cover);
    await tester.pump();
    for (final name in ['03-open-a', '04-open-b', '05-open-c']) {
      await _wait(tester, 250);
      await _shot(tester, name);
    }
    await _wait(tester);
    expect(_cover, findsNothing);
    expect(find.text('7 / 34'), findsOneWidget);
    await _shot(tester, '06-identity');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short swipe falls back and a long swipe turns the page', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(_cover);
    await tester.pump();
    await _wait(tester);
    await tester.timedDragFrom(
      const Offset(300, 400),
      const Offset(-70, 0),
      const Duration(milliseconds: 600),
    );
    await _wait(tester);
    expect(find.text('7 / 34'), findsOneWidget);

    final gesture = await tester.startGesture(const Offset(330, 400));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 40));
      if (i == 5) await _shot(tester, '07-swipe-a');
    }
    await _shot(tester, '07-swipe-b');
    await gesture.moveBy(const Offset(-90, 0));
    await gesture.up();
    await tester.pump();
    await _wait(tester);
    expect(find.text('7 / 34'), findsNothing);
    expect(find.bySemanticsLabel('Hà Nội'), findsOneWidget);
    expect(find.text('12/1/2026'), findsOneWidget);
    await _shot(tester, '08-stamps');
  });

  for (final (name, size) in [
    ('phone', const Size(390, 844)),
    ('small', const Size(320, 568)),
    ('landscape', const Size(844, 390)),
    ('tablet', const Size(1024, 768)),
  ]) {
    testWidgets('every page turns and the book closes on $name', (
      tester,
    ) async {
      await _open(tester, size: size);
      var turns = 0;
      do {
        await tester.tap(_next);
        await tester.pump();
        await _wait(tester, 400);
        await _shot(tester, '$name-${turns.toString().padLeft(2, '0')}-mid');
        await _wait(tester, 900);
        await _shot(tester, '$name-${turns.toString().padLeft(2, '0')}-over');
        await _wait(tester);
        await _shot(tester, '$name-${turns.toString().padLeft(2, '0')}-rest');
        expect(tester.takeException(), isNull);
        turns++;
      } while (_cover.evaluate().isEmpty && turns < 20);
      // The closed book turned itself over to the front cover.
      expect(find.text('SOVO PASSPORT'), findsOneWidget);
      expect(
        _enabled(tester, find.byKey(const ValueKey('passportPrevious'))),
        isFalse,
      );
      expect(turns, size.width > 500 ? 6 : 9);
      expect(_cover, findsOneWidget);
    });
  }

  test('the lamp lights a cover by its angle', () {
    BookVector turned(double angle) =>
        (x: math.sin(angle), y: 0, z: math.cos(angle));
    expect(BookLight.brightness(turned(0)), closeTo(0, 1e-9));
    expect(BookLight.brightness(turned(-.4)), greaterThan(0));
    expect(BookLight.brightness(turned(.8)), lessThan(-.3));
    expect(BookLight.paperShade(0, back: false), closeTo(0, 1e-9));
    expect(BookLight.paperShade(math.pi, back: true), closeTo(0, 1e-9));
  });

  testWidgets('the sticker stays in sight on the pages before and after it', (
    tester,
  ) async {
    await _open(tester, still: true);
    final sticker = find.text('Xin chào, tôi là');
    for (var turned = 0; turned < 5; turned++) {
      expect(sticker, findsWidgets, reason: 'after $turned turns');
      await tester.tap(_next);
      await tester.pump();
    }
  });

  testWidgets('a design and a material change both covers', (tester) async {
    addTearDown(() {
      passportThemeNotifier.value = 'obsidian';
      passportMaterialNotifier.value = PassportMaterial.leather;
    });
    for (final material in PassportMaterial.values) {
      passportThemeNotifier.value = '01';
      passportMaterialNotifier.value = material;
      await _open(tester);
      if (_shots != null) {
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/travel/provinces/01.jpg'),
            tester.element(_cover),
          ),
        );
        await tester.pump();
      }
      await _shot(tester, 'theme-${material.name}-front');
      final gesture = await tester.startGesture(tester.getCenter(_cover));
      for (var i = 0; i < 24; i++) {
        await gesture.moveBy(const Offset(10, 1));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final surfaces = tester
          .widgetList<CoverSurface>(find.byType(CoverSurface))
          .map((surface) => surface.material);
      expect(surfaces, everyElement(material));
      expect(find.byType(Image), findsOneWidget);
      await _shot(tester, 'theme-${material.name}-back');
      await gesture.up();
      await _wait(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('reduced motion changes the page at once', (tester) async {
    await _open(tester, still: true);
    await tester.tap(_cover);
    await tester.pump();
    expect(find.text('7 / 34'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('hidden places show a note and no numbers', (tester) async {
    await _open(
      tester,
      still: true,
      response: {..._response, 'geographyStatus': 'hidden'},
    );
    await tester.tap(_cover);
    await tester.pump();
    expect(find.text('7 / 34'), findsNothing);
    await tester.tap(_next);
    await tester.pump();
    expect(find.bySemanticsLabel('Hà Nội'), findsNothing);
  });

  testWidgets('last passport page opens the hub with the same API', (
    tester,
  ) async {
    await _open(tester, still: true);
    final book = find.byType(TravelPassportBookScreen);
    final api = tester.widget<TravelPassportBookScreen>(book).api;
    final hubEntry = find.byKey(const ValueKey('passport-book-travel-hub'));
    for (
      var turn = 0;
      turn < 12 && hubEntry.hitTestable().evaluate().isEmpty;
      turn++
    ) {
      await tester.tap(_next);
      await tester.pumpAndSettle();
    }
    expect(hubEntry.hitTestable(), findsOneWidget);
    await tester.tap(hubEntry);
    await tester.pumpAndSettle();
    final hub = find.byType(TravelHubScreen);
    expect(hub, findsOneWidget);
    expect(tester.widget<TravelHubScreen>(hub).api, same(api));
    await tester.tap(find.byTooltip(tr(tester.element(hub), 'common.back')));
    await tester.pumpAndSettle();
    expect(book, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the summary opens the book without another request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _PassportApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TravelPassportSummaryScreen(
          api: api,
          travelHubBuilder: (_) => TravelHubScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('passport-open-book')));
    await tester.pump();
    await _wait(tester, 600);
    expect(find.byKey(const ValueKey('travel-passport-book')), findsOneWidget);
    expect(api.calls, 1);
  });
}
