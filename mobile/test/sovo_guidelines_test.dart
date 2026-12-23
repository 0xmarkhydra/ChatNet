import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/theme.dart';

import 'support/sovo_catalog.dart';

Widget _app(ThemeData theme, Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: theme,
  home: Scaffold(body: child),
);

// The app font is deliberately not loaded: the contrast guideline samples
// pixels, and thin anti-aliased glyphs make it report colours no style uses.
void main() {
  for (final (name, theme) in [
    ('light', buildSocoTheme()),
    ('dark', buildSocoDarkTheme()),
  ]) {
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
}
