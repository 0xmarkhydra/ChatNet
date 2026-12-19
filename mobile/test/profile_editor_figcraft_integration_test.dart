import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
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

  const localized = <String, (String, String, String, String, String)>{
    'en': (
      'Display name',
      'Enter a display name',
      'Bio',
      'Discard changes',
      'Save profile',
    ),
    'zh': ('显示名称', '输入显示名称', '个人简介', '放弃更改', '保存个人资料'),
    'ja': ('表示名', '表示名を入力', '自己紹介', '変更を破棄', 'プロフィールを保存'),
    'ko': ('표시 이름', '표시 이름 입력', '자기소개', '변경사항 취소', '프로필 저장'),
  };
  for (final entry in localized.entries) {
    testWidgets('PF-02 editor follows the ${entry.key} locale', (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      dispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = DemoApi()..preferences['appLocale'] = entry.key;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-profile')));
      await tester.pumpAndSettle();
      final edit = find.byKey(const ValueKey('profile-edit-open'));
      await Scrollable.ensureVisible(tester.element(edit), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(edit.hitTestable());
      await tester.pumpAndSettle();

      final (name, nameHint, bio, cancel, save) = entry.value;
      final field = find.byKey(const ValueKey('profile-display-name'));
      expect(UiTranslations.localeOf(tester.element(field)), entry.key);
      expect(find.text(name), findsOneWidget);
      expect(tester.widget<TextField>(field).decoration!.hintText, nameHint);
      expect(find.text(bio), findsOneWidget);
      expect(find.text('Tên hiển thị'), findsNothing);
      final saveButton = find.widgetWithText(FilledButton, save);
      final cancelButton = find.widgetWithText(OutlinedButton, cancel);
      await Scrollable.ensureVisible(tester.element(saveButton), alignment: .5);
      await tester.pumpAndSettle();
      expect(saveButton.hitTestable(), findsOneWidget);
      expect(cancelButton.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}
