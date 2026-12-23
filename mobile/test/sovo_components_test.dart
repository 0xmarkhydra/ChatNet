import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/sovo/sovo.dart';
import 'package:soco/theme.dart';

import 'support/sovo_catalog.dart';

/// Loads the app text font and the Lucide icon font so goldens show real
/// glyphs instead of test boxes.
Future<void> _loadAppFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest) {
    final name = family['family'] as String;
    if (name != kSovoFontFamily && !name.contains('lucide')) continue;
    final loader = FontLoader(name);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: theme,
  home: Scaffold(body: child),
);

void main() {
  setUpAll(_loadAppFonts);

  for (final (name, theme) in [
    ('light', buildSocoTheme()),
    ('dark', buildSocoDarkTheme()),
  ]) {
    testWidgets('catalog matches the $name golden', (tester) async {
      tester.view.physicalSize = const Size(390, 1240);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(theme, const SingleChildScrollView(child: SovoCatalog())),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(
        find.byType(SovoCatalog),
        matchesGoldenFile('goldens/sovo_catalog_$name.png'),
      );
    });

    testWidgets('$name components meet the touch target guideline', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(theme, const SingleChildScrollView(child: SovoCatalog())),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('buttons call back, and ignore taps while disabled or busy', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        buildSocoTheme(),
        Column(
          children: [
            SovoButton(label: 'Go', onPressed: () => taps++),
            const SovoButton(label: 'Off', onPressed: null),
            SovoButton(label: 'Busy', loading: true, onPressed: () => taps++),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('Off'));
    await tester.tap(find.text('Busy'));
    expect(taps, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('primary button uses the role colours in both themes', (
    tester,
  ) async {
    for (final (theme, colors) in [
      (buildSocoTheme(), SovoColors.light),
      (buildSocoDarkTheme(), SovoColors.dark),
    ]) {
      await tester.pumpWidget(
        _app(theme, SovoButton(label: 'Go', onPressed: () {})),
      );
      await tester.pumpAndSettle();
      final style = tester.widget<TextButton>(find.byType(TextButton)).style!;
      expect(style.backgroundColor!.resolve({}), colors.primary);
      expect(style.foregroundColor!.resolve({}), colors.onPrimary);
    }
  });

  testWidgets('chips toggle and announce their state', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      _app(
        buildSocoTheme(),
        StatefulBuilder(
          builder: (context, setState) => SovoChip(
            label: 'Chưa đọc',
            count: 120,
            selected: selected,
            onSelected: (value) => setState(() => selected = value),
          ),
        ),
      ),
    );
    expect(find.text('99+'), findsOneWidget);
    await tester.tap(find.text('Chưa đọc'));
    await tester.pump();
    expect(selected, isTrue);
    expect(
      tester.getSemantics(find.byType(SovoChip)),
      isSemantics(isButton: true, isSelected: true, hasTapAction: true),
    );
  });

  testWidgets('sheet opens with its title and closes', (tester) async {
    await tester.pumpWidget(
      _app(
        buildSocoDarkTheme(),
        Builder(
          builder: (context) => SovoButton(
            label: 'Open',
            onPressed: () => showSovoSheet<void>(
              context: context,
              title: 'Thêm điểm dừng',
              builder: (_) => const Text('Body'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Thêm điểm dừng'), findsOneWidget);
    expect(find.text('Body'), findsOneWidget);
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    expect(sheet.backgroundColor, SocoDarkColors.surface);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Body'), findsNothing);
  });

  testWidgets('empty state hides its action without a handler', (tester) async {
    await tester.pumpWidget(
      _app(
        buildSocoTheme(),
        const SovoEmptyState(
          icon: LucideIcons.sparkles,
          title: 'Trống',
          actionLabel: 'Thêm',
        ),
      ),
    );
    expect(find.text('Trống'), findsOneWidget);
    expect(find.text('Thêm'), findsNothing);
  });

  testWidgets('list rows stay one line for long titles', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        buildSocoTheme(),
        SovoListRow(
          title: 'Một cái tên rất rất dài để kiểm tra việc cắt chữ ở cuối dòng',
          subtitle: 'Phụ đề',
          trailing: Text('09:41', style: TextStyle(color: socoMuted)),
          onTap: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(SovoListRow)).height,
      greaterThanOrEqualTo(56),
    );
  });
}
