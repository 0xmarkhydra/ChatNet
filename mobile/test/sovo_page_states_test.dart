import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/sovo/sovo.dart';
import 'package:soco/theme.dart';
import 'package:soco/widgets.dart';

Future<void> _pump(WidgetTester tester, Widget child, {bool dark = false}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('page states are readable and accessible (dark=$dark)', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var retried = 0;
      var acted = 0;
      await _pump(
        tester,
        Column(
          children: [
            SovoEmptyState(
              icon: LucideIcons.sparkles,
              title: 'Chưa có Tin nổi bật',
              message: 'Ghim tin hay nhất lên hồ sơ.',
              actionLabel: 'Đăng tin',
              onAction: () => acted++,
              compact: true,
            ),
            SovoErrorState(
              title: 'Không tải được bảng tin',
              message: 'Kiểm tra kết nối rồi thử lại.',
              retryLabel: 'Thử lại',
              onRetry: () => retried++,
            ),
            SovoErrorState(
              title: 'Không tải được Tin nổi bật.',
              retryLabel: 'Thử lại',
              onRetry: () => retried++,
              compact: true,
            ),
            const SovoLoadingState(label: 'Đang tải...'),
          ],
        ),
        dark: dark,
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

      await tester.tap(find.text('Đăng tin'));
      await tester.tap(find.text('Thử lại').first);
      await tester.tap(find.text('Thử lại').last);
      expect((acted, retried), (1, 2));
      expect(find.bySemanticsLabel('Đang tải...'), findsOneWidget);
      handle.dispose();
    });
  }

  testWidgets('a disabled retry stays visible but cannot be pressed', (
    tester,
  ) async {
    await _pump(
      tester,
      const SovoErrorState(
        title: 'Không tải được',
        retryLabel: 'Thử lại',
        onRetry: null,
      ),
    );
    final button = tester.widget<TextButton>(
      find.descendant(
        of: find.byType(SovoButton),
        matching: find.byType(TextButton),
      ),
    );
    expect(button.enabled, isFalse);
  });

  testWidgets('legacy EmptyState draws the Sovo empty state with its action', (
    tester,
  ) async {
    var tapped = false;
    await _pump(
      tester,
      EmptyState(
        icon: LucideIcons.receiptText,
        title: 'Chưa có đơn hàng nào',
        description: 'Tạo đơn từ Giỏ hàng.',
        action: TextButton(
          onPressed: () => tapped = true,
          child: const Text('Giỏ hàng'),
        ),
      ),
    );
    expect(find.byType(SovoEmptyState), findsOneWidget);
    expect(find.text('Chưa có đơn hàng nào'), findsOneWidget);
    expect(find.text('Tạo đơn từ Giỏ hàng.'), findsOneWidget);
    await tester.tap(find.text('Giỏ hàng'));
    expect(tapped, isTrue);
  });
}
