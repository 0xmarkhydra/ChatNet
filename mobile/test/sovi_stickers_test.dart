import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/data/sovi_stickers.dart';

void main() {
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
    final hungry = suggestCatalogStickers(defaultStickerPacks, 'tối nay đói bụng quá');
    expect(hungry.first.slug, 'daily-hungry');
    final alo = suggestCatalogStickers(defaultStickerPacks, 'ủa alo chuyện gì vậy');
    expect(alo.first.slug, 'slang-alo');
    final cat = suggestCatalogStickers(defaultStickerPacks, 'não trống rỗng quá');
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
}
