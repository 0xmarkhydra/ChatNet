import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/data/sovi_stickers.dart';
import 'package:soco/presentation/chat_rich_media.dart';

void main() {
  testWidgets('small sticker picker scrolls with keyboard open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await showStickerPicker(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'mèo');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();

    final sticker = find.byKey(const ValueKey('sticker-cat-01-curious'));
    await tester.scrollUntilVisible(
      sticker,
      80,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.tap(sticker);
    await tester.pumpAndSettle();
    expect(selected, contains('cat-01-curious'));
  });

  test('defaultStickerPacks has 6 packs and 78 unique stickers/memes', () {
    final all = defaultStickerPacks.expand((p) => p.stickers).toList();
    expect(defaultStickerPacks.length, 6);
    expect(all.length, 78);
    expect(all.map((i) => i.slug).toSet().length, 78);
    expect(soviFallbackPack.stickers.where((i) => i.isMeme).length, 8);
    final cats = defaultStickerPacks.firstWhere((p) => p.slug == 'real-cats');
    expect(cats.stickers.length, 30);
  });

  test('URL safety and asset mapping', () {
    expect(isSafeStickerUrl('/stickers/sovi/clean/sovi-hi.webp'), isTrue);
    expect(isSafeStickerUrl('https://cdn.example.com/a.webp'), isTrue);
    expect(isSafeStickerUrl('http://insecure.example.com/a.webp'), isFalse);
    expect(isSafeStickerUrl('/stickers/../secret'), isFalse);
    expect(
      stickerAssetPath('/stickers/sovi/clean/sovi-hi.webp'),
      'assets/stickers/sovi/clean/sovi-hi.webp',
    );
  });

  test('locale labels, meme captions, and accent-insensitive search', () {
    final meme = soviFallbackPack.stickers.firstWhere(
      (i) => i.slug == 'meme-this-is-fine',
    );
    expect(meme.labelFor('vi'), 'Mọi chuyện vẫn ổn');
    expect(meme.labelFor('en_US'), 'This is fine');
    expect(
      meme.imageFor(memeCaptionVi: false),
      '/stickers/sovi/clean/meme-this-is-fine.webp',
    );
    expect(
      meme.imageFor(memeCaptionVi: true),
      '/stickers/sovi/meme-vi/meme-this-is-fine.webp',
    );
    expect(meme.matches('chuyen van on'), isTrue);
    expect(meme.matches('nonexistent-xyz'), isFalse);
  });

  test('suggests relevant Zalo/TikTok stickers for Vietnamese drafts', () {
    final boss = suggestCatalogStickers(defaultStickerPacks, 'dạ sếp em nhận');
    expect(boss.first.slug, 'work-yes-boss');
    final hungry = suggestCatalogStickers(
      defaultStickerPacks,
      'tối nay đói bụng quá',
    );
    expect(hungry.first.slug, 'daily-hungry');
    final alo = suggestCatalogStickers(
      defaultStickerPacks,
      'ủa alo chuyện gì vậy',
    );
    expect(alo.first.slug, 'slang-alo');
    final cat = suggestCatalogStickers(
      defaultStickerPacks,
      'não trống rỗng quá',
    );
    expect(cat.first.slug, 'cat-04-blank');
    expect(
      cat.first.imageFor(memeCaptionVi: false),
      '/stickers/cats/clean/cat-04-blank.webp',
    );
    expect(
      cat.first.imageFor(memeCaptionVi: true),
      '/stickers/cats/meme-vi/cat-04-blank.webp',
    );
    expect(suggestCatalogStickers(defaultStickerPacks, '/help'), isEmpty);
  });

  test('requires a complete, relevant phrase', () {
    for (final draft in [
      'em đang ở nhà',
      'cho mình hỏi',
      'doi',
      'hungr',
      '/hello',
      'xyz',
    ]) {
      expect(suggestCatalogStickers(defaultStickerPacks, draft), isEmpty);
    }
    expect(
      suggestCatalogStickers(
        defaultStickerPacks,
        'mình đói bụng quá',
      ).map((item) => item.slug),
      contains('daily-hungry'),
    );
    expect(
      suggestCatalogStickers(
        defaultStickerPacks,
        '你好',
      ).map((item) => item.slug),
      contains('sovi-hi'),
    );
  });
}
