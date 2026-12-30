import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/chat_wallpaper_sheet.dart';
import 'package:soco/presentation/chat_information_sheet.dart';

import 'support/light_theme.dart';

class _WallpaperApi extends DemoApi {
  final writes = <(String, Json?)>[];
  bool reject = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'PUT' && path.endsWith('/wallpaper')) {
      writes.add((path, body));
      if (reject) throw StateError('fixture denied wallpaper update');
      return <String, dynamic>{};
    }
    return super.request(method, path, body);
  }
}

Finder _tile(String value) => find.byKey(ValueKey('chat-wallpaper-$value'));

Future<void> _showPicker(
  WidgetTester tester, {
  String title = 'Đổi hình nền hội thoại',
}) async {
  await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
  await tester.pumpAndSettle();
  final entry = find.text(title);
  await tester.scrollUntilVisible(
    entry,
    90,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('chat-info-panel')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  expect(entry.hitTestable(), findsOneWidget);
  await tester.tap(entry.hitTestable());
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('chat-wallpaper-sheet')), findsOneWidget);
}

void _expectBackground(Color color) {
  expect(
    find.ancestor(
      of: find.byKey(const ValueKey('conversation-header')),
      matching: find.byWidgetPredicate(
        (w) => w is ColoredBox && w.color == color,
      ),
    ),
    findsWidgets,
  );
}

void main() {
  testWidgets('DM-17 wallpaper sheet title remains readable on OLED', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? selection;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selection = await showChatWallpaperSheet(
                  context,
                  options: const [
                    (
                      value: 'default',
                      label: 'Default',
                      color: Color(0xFFF0F2F5),
                    ),
                    (value: 'green', label: 'Green', color: Color(0xFFDCEEE2)),
                  ],
                  selected: 'default',
                );
              },
              child: const Text('Open wallpaper fixture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open wallpaper fixture'));
    await tester.pumpAndSettle();
    final header = tester.widget<ChatSheetHeader>(find.byType(ChatSheetHeader));
    final title = tester.widget<Text>(find.text(header.title));
    expect(title.style?.color, SovoDark.text);
    final colors = Theme.of(
      tester.element(find.byType(ChatSheetHeader)),
    ).colorScheme;
    expect(
      (SovoDark.text.computeLuminance() + .05) /
          (colors.surface.computeLuminance() + .05),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      tester.widget<Semantics>(_tile('default')).properties.selected,
      isTrue,
    );
    await tester.tap(_tile('green'));
    await tester.pumpAndSettle();
    expect(selection, 'green');
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets(
      'ST-02a previews five options and updates only room 2 at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 580);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (width == 320) {
          tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
          addTearDown(
            tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
          );
        }
        useLightTheme();
        final api = _WallpaperApi()..stories.clear();
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('rail-room-2')));
        await tester.pumpAndSettle();
        const colors = {
          'default': Color(0xFFF4F6FC),
          'blue': Color(0xFFDCECFF),
          'green': Color(0xFFDCEEE2),
          'rose': Color(0xFFF9E3EB),
          'sand': Color(0xFFF7ECDA),
        };
        _expectBackground(colors['default']!);

        await _showPicker(tester);
        for (final option in colors.entries) {
          final tile = _tile(option.key);
          expect(tester.getSize(tile).shortestSide, greaterThanOrEqualTo(44));
          expect(
            tester.widget<Semantics>(tile).properties.selected,
            option.key == 'default',
          );
          final swatch = find.byKey(
            ValueKey('chat-wallpaper-swatch-${option.key}'),
          );
          final box =
              tester.widget<DecoratedBox>(swatch).decoration as BoxDecoration;
          expect(box.color, option.value);
        }
        final first = tester.getRect(_tile('default'));
        expect(tester.getTopLeft(_tile('blue')).dy, first.top);
        expect(tester.getTopLeft(_tile('green')).dy, first.top);
        expect(
          tester.getTopLeft(_tile('rose')).dy,
          greaterThanOrEqualTo(first.bottom),
        );
        expect(find.text('Ảnh riêng'), findsNothing);
        expect(find.text('Áp dụng tất cả'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('chat-wallpaper-close')));
        await tester.pumpAndSettle();
        expect(api.writes, isEmpty);
        _expectBackground(colors['default']!);

        await _showPicker(tester);
        await tester.ensureVisible(_tile('green'));
        await tester.tap(_tile('green').hitTestable());
        await tester.pumpAndSettle();
        expect(api.writes.single.$1, '/api/conversations/2/wallpaper');
        expect(api.writes.single.$2, {'wallpaper': 'green'});
        _expectBackground(colors['green']!);

        await _showPicker(tester);
        expect(
          tester.widget<Semantics>(_tile('green')).properties.selected,
          isTrue,
        );
        api.reject = true;
        await tester.ensureVisible(_tile('sand'));
        await tester.tap(_tile('sand').hitTestable());
        await tester.pumpAndSettle();
        expect(api.writes, hasLength(2));
        expect(api.writes.last.$1, '/api/conversations/2/wallpaper');
        expect(api.writes.last.$2, {'wallpaper': 'sand'});
        _expectBackground(colors['green']!);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (locale, title, labels) in [
    (
      'en',
      'Change chat wallpaper',
      ['Default', 'Blue', 'Green', 'Pink', 'Cream'],
    ),
    ('zh', '更改聊天背景', ['默认', '蓝色', '绿色', '粉色', '米色']),
    ('ja', 'チャットの壁紙を変更', ['デフォルト', '青', '緑', 'ピンク', 'クリーム']),
    ('ko', '채팅 배경 변경', ['기본', '파란색', '초록색', '분홍색', '크림색']),
  ]) {
    testWidgets('ST-02a wallpaper labels follow app locale: $locale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _WallpaperApi()
        ..stories.clear()
        ..preferences['appLocale'] = locale;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pumpAndSettle();

      await _showPicker(tester, title: title);
      final sheet = find.byKey(const ValueKey('chat-wallpaper-sheet'));
      expect(
        find.descendant(of: sheet, matching: find.text(title)),
        findsOneWidget,
      );
      for (final label in labels) {
        expect(
          find.descendant(of: sheet, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: sheet, matching: find.text('Mặc định')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('chat-wallpaper-close')));
      await tester.pumpAndSettle();
      expect(api.writes, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    });
  }
}
