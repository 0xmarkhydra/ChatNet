import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/language_picker.dart';

void main() {
  testWidgets('AU-02 language rows fit narrow text and keep catalog search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 570);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showLanguagePicker(
                  context,
                  selected: 'vi',
                  title: 'Ngôn ngữ ứng dụng',
                  allowAuto: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    Finder row(String code) => find.byKey(ValueKey('language-option-$code'));
    expect(row('auto'), findsOneWidget);
    await tester.scrollUntilVisible(
      row('vi'),
      70,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(tester.getSize(row('vi')).height, greaterThanOrEqualTo(56));
    expect(tester.widget<ListTile>(row('vi')).selected, isTrue);
    expect(
      find.descendant(
        of: row('vi'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AppIcon && widget.icon == LucideIcons.circleCheck,
        ),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'never matches locale');
    await tester.pumpAndSettle();
    expect(row('vi'), findsNothing);
    expect(row('auto'), findsNothing);
    await tester.enterText(find.byType(TextField), 'France');
    await tester.pumpAndSettle();
    expect(row('fr'), findsOneWidget);
    expect(row('vi'), findsNothing);
    await tester.tap(row('fr').hitTestable());
    await tester.pumpAndSettle();
    expect(result, 'fr');
    expect(tester.takeException(), isNull);
  });
}
