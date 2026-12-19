import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/widgets.dart';

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets('PF-02 keeps profile edit and save usable at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final api = DemoApi();
      final originalUsername = api.user['username'];
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-profile')));
      await tester.pumpAndSettle();
      final edit = find.byKey(const ValueKey('profile-edit-open'));
      await tester.ensureVisible(edit);
      await tester.tap(edit.hitTestable());
      await tester.pumpAndSettle();

      final name = find.byKey(const ValueKey('profile-display-name'));
      final bio = find.byKey(const ValueKey('profile-bio'));
      final avatar = find.descendant(
        of: find.byKey(const ValueKey('profile-avatar-edit')),
        matching: find.byType(UserAvatar),
      );
      expect(tester.getSize(avatar), const Size.square(78));
      expect(tester.getSize(name).height, greaterThanOrEqualTo(56));
      expect(tester.getSize(bio).height, greaterThanOrEqualTo(74));
      final bioField = tester.widget<TextField>(bio);
      expect(bioField.maxLength, 160);
      expect(
        (bioField.decoration!.focusedBorder as OutlineInputBorder)
            .borderSide
            .color,
        Theme.of(tester.element(bio)).colorScheme.primary,
      );

      final save = find.widgetWithText(FilledButton, 'Lưu hồ sơ');
      await tester.ensureVisible(name);
      await tester.enterText(name, '');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(name, 'Tên thử hồ sơ');
      await tester.ensureVisible(bio);
      await tester.enterText(bio, 'Tiểu sử thử giao diện');
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(save), alignment: .5);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save.hitTestable());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.profile['displayName'], 'Tên thử hồ sơ');
      expect(api.profile['bio'], 'Tiểu sử thử giao diện');
      expect(api.user['username'], originalUsername);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}
