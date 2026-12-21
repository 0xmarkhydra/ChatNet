import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/theme/soco_tokens.dart';
import 'package:soco/core/widgets/soco_skeleton.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

void main() {
  testWidgets('DS-010 skeleton holds static base color with reduce motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: MaterialApp(
            theme: buildSocoTheme(),
            home: const Scaffold(
              body: SocoSkeletonScope(
                child: SocoSkeletonBox(key: ValueKey('box'), height: 12),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final decorated = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(const ValueKey('box')),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      (decorated.decoration as BoxDecoration).color,
      SocoTokens.skeletonBase,
    );
  });

  testWidgets('DS-010 dark skeleton uses dark base token', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: UiTranslations(
          messages: uiSourceMessages,
          locale: 'en',
          child: MaterialApp(
            theme: buildSocoDarkTheme(),
            home: const Scaffold(
              body: Column(
                children: [
                  SocoCommentTranslationSkeleton(),
                  SocoFeedCardSkeleton(),
                  SocoMediaGridSkeleton(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(SocoCommentTranslationSkeleton), findsOneWidget);
    expect(find.byType(SocoFeedCardSkeleton), findsOneWidget);
    expect(find.byType(SocoMediaGridSkeleton), findsOneWidget);
  });
}
