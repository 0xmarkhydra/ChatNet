import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/data/sovi_stickers.dart';

void main() {
  test('soviFallbackPack has 16 stickers and 8 memes with unique slugs', () {
    final items = soviFallbackPack.stickers;
    expect(items.where((i) => !i.isMeme).length, 16);
    expect(items.where((i) => i.isMeme).length, 8);
    expect(items.map((i) => i.slug).toSet().length, 24);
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
}
