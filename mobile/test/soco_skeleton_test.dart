import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/soco_skeleton.dart';
import 'package:soco/localization.dart';

Widget _host({required bool reduceMotion, required Widget child}) =>
    UiTranslations(
      messages: const {},
      locale: 'vi',
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(body: child),
        ),
      ),
    );

Color _barColor(WidgetTester tester) {
  final box = tester.widget<Container>(
    find.descendant(
      of: find.byType(SocoSkeletonBar),
      matching: find.byType(Container),
    ),
  );
  return (box.decoration! as BoxDecoration).color!;
}

void main() {
  testWidgets('DS-15 skeleton shimmers between the light tokens', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        reduceMotion: false,
        child: const SocoSkeleton(child: SocoSkeletonBar()),
      ),
    );
    expect(_barColor(tester), SocoSkeletonColors.lightBase);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(_barColor(tester), SocoSkeletonColors.lightHighlight);
    expect(find.bySemanticsLabel('Đang tải nội dung'), findsOneWidget);
  });

  testWidgets('DS-15 reduced motion keeps the skeleton still', (tester) async {
    await tester.pumpWidget(
      _host(reduceMotion: true, child: SocoSkeleton.list(rows: 2)),
    );
    await tester.pumpAndSettle();
    expect(_barColorFirst(tester), SocoSkeletonColors.lightBase);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_barColorFirst(tester), SocoSkeletonColors.lightBase);
  });
}

Color _barColorFirst(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(SocoSkeletonBar).first,
          matching: find.byType(Container),
        )
        .first,
  );
  return (box.decoration! as BoxDecoration).color!;
}
