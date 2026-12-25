import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/presentation/travel_screen.dart';
import 'package:soco/features/profile/presentation/trip_cover_art.dart';
import 'package:soco/features/profile/presentation/trip_cover_tint.dart';
import 'package:soco/theme.dart';

Uint8List _pixels(List<(int, List<int>)> runs) => Uint8List.fromList([
  for (final (count, rgb) in runs)
    for (var i = 0; i < count; i++) ...[...rgb, 255],
]);

void _readable(SovoColors c, String label) {
  expect(
    contrastRatio(c.onPrimary, c.primary),
    greaterThanOrEqualTo(4.5),
    reason: '$label: text on the button',
  );
  expect(
    contrastRatio(c.accent, c.surface),
    greaterThanOrEqualTo(4.5),
    reason: '$label: accent on the page',
  );
  expect(
    contrastRatio(c.onPrimarySoft, c.primarySoft),
    greaterThanOrEqualTo(4.5),
    reason: '$label: text on the soft fill',
  );
}

void main() {
  setUp(clearCoverTints);

  test('the busiest real colour wins, greys do not count', () {
    final sea = dominantCoverColour(
      _pixels([
        (500, [20, 110, 200]),
        (300, [128, 128, 128]),
        (200, [250, 250, 250]),
        (60, [220, 40, 40]),
      ]),
    )!;
    final hue = HSVColor.fromColor(sea).hue;
    expect(hue, inInclusiveRange(195, 225));

    expect(
      dominantCoverColour(
        _pixels([
          (900, [128, 128, 128]),
          (100, [10, 10, 10]),
        ]),
      ),
      isNull,
    );
    expect(dominantCoverColour(Uint8List(0)), isNull);
  });

  test('cover colours keep every pair readable in light and dark', () {
    for (final tint in [
      SovoColors.light.warning,
      SovoColors.light.success,
      SovoColors.dark.like,
      SovoColors.light.info,
      SovoColors.light.secondary,
      SovoColors.dark.surface2,
      SovoColors.light.bg,
    ]) {
      for (final base in [SovoColors.light, SovoColors.dark]) {
        final tinted = tintedSovo(base, tint);
        _readable(tinted, '$tint on ${base.brightness}');
        expect(tinted.bg, base.bg, reason: 'only the primary roles change');
        expect(tinted.text, base.text);
      }
    }
  });

  test('a readable colour keeps its hue', () {
    final dark = readableAgainst(
      SovoColors.light.warning,
      SovoColors.light.onPrimary,
    );
    expect(
      contrastRatio(dark, SovoColors.light.onPrimary),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      HSLColor.fromColor(dark).hue,
      closeTo(HSLColor.fromColor(SovoColors.light.warning).hue, 2),
    );
  });

  testWidgets('a trip page takes on its cover colour', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const trip = {
      'id': 'sea',
      'title': 'Biển xanh',
      'cover': {'preset': 'coast'},
    };
    final image = TripCoverArt.image(trip['cover'] as Map<String, dynamic>)!;
    expect(image.$1, 'preset:coast');
    // Decoding needs real time; the page then reads the colour from cache.
    final tint = await tester.runAsync(() => coverTint(image.$1, image.$2));
    expect(tint, isNotNull);

    final api = DemoApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openTravelTrip(context, api, {...trip}),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-cover-tint')), findsOneWidget);

    final page = tester.element(find.byKey(const ValueKey('trip-theme')));
    final base = Theme.of(page).extension<SovoColors>()!;
    final inner = tester.element(find.byType(TabBar));
    final tinted = Theme.of(inner).extension<SovoColors>()!;
    expect(tinted.primary, isNot(base.primary));
    expect(tinted.primary, tintedSovo(base, tint!).primary);
    _readable(tinted, 'coast');

    final button = tester.widget<FilledButton>(find.byType(FilledButton).last);
    expect(button.style!.backgroundColor!.resolve({}), tinted.primary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a trip without a cover keeps the app colours', (tester) async {
    final api = DemoApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openTravelTrip(context, api, {
              'id': 'plain',
              'title': 'Chưa có ảnh bìa',
            }),
            child: const Text('Mở'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-cover-tint')), findsNothing);
    final inner = tester.element(find.byType(TabBar));
    expect(
      Theme.of(inner).extension<SovoColors>()!.primary,
      SovoColors.light.primary,
    );
  });
}
