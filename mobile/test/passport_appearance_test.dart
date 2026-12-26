import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/profile/models/passport_appearance.dart';

void main() {
  test('parses, validates, and clamps PassportAppearance safely', () {
    final parsed = PassportAppearance.fromJson({
      'designId': '01',
      'material': 'fabric',
      'foil': 'gold',
      'tagline': '  Đi   khắp   Việt Nam  ',
      'stickers': [
        {
          'id': 'st-1',
          'url': '/stickers/cats/meme-vi/cat-01-curious.webp',
          'target': 'cover',
          'x': 200,
          'y': -5,
          'scale': 3,
          'rotate': 90,
        },
        {
          'id': 'bad',
          'url': 'https://evil.example/x.png',
          'target': 'cover',
          'x': 50,
          'y': 50,
          'scale': 1,
        },
        {
          'id': 'st-1',
          'url': '/stickers/sovi/clean/sovi-ok.webp',
          'target': 'identity',
          'x': 50,
          'y': 50,
          'scale': 1,
        },
        {
          'id': 'st-2',
          'url': '/stickers/sovi/clean/sovi-hi.webp',
          'target': 'identity',
          'x': 30,
          'y': 70,
          'scale': 0,
          'rotate': -10,
        },
      ],
    });

    expect(parsed, isNotNull);
    expect(parsed!.designId, '01');
    expect(parsed.material, 'fabric');
    expect(parsed.foil, PassportFoil.gold);
    expect(parsed.tagline, 'Đi khắp Việt Nam');
    expect(parsed.coverStickers.length, 1);
    expect(parsed.identityStickers.length, 1);
    expect(parsed.coverStickers.first.x, 92);
    expect(parsed.coverStickers.first.y, 8);
    expect(parsed.coverStickers.first.scale, 1.6);
    expect(parsed.coverStickers.first.rotate, 45);
    expect(parsed.identityStickers.first.scale, 1.0);
    expect(
      parsed.coverStickers.first.assetPath,
      'assets/stickers/cats/meme-vi/cat-01-curious.webp',
    );
  });

  test('rejects unsafe sticker URLs', () {
    expect(isSafePassportStickerUrl('/stickers/../secret.png'), isFalse);
    expect(isSafePassportStickerUrl('https://cdn.example/a.png'), isFalse);
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/bad.svg'), isFalse);
    expect(
      isSafePassportStickerUrl('/stickers/cats/meme-vi/cat-01-curious.webp'),
      isTrue,
    );
  });
}
