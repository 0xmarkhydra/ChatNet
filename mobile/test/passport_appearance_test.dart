import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/profile/models/passport_appearance.dart';

void main() {
  test('snaps placements to canonical fixed slots safely', () {
    final parsed = PassportAppearance.fromJson({
      'designId': '01',
      'material': 'fabric',
      'foil': 'gold',
      'tagline': '  Đi   khắp   Việt Nam  ',
      'stickers': [
        {
          'id': 'cover-tl',
          'url': '/stickers/cats/meme-vi/cat-01-curious.webp',
          'target': 'identity',
          'x': 200,
          'y': -5,
          'scale': 3,
          'rotate': 90,
        },
        {
          'id': 'free-slot',
          'url': '/stickers/sovi/clean/sovi-hi.webp',
        },
        {
          'id': 'cover-tl',
          'url': '/stickers/sovi/clean/sovi-ok.webp',
        },
        {
          'id': 'id-br',
          'url': '/stickers/sovi/clean/sovi-hi.webp',
          'target': 'cover',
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
    expect(parsed.coverStickers.first.x, 18);
    expect(parsed.coverStickers.first.y, 16);
    expect(parsed.coverStickers.first.scale, 0.9);
    expect(parsed.coverStickers.first.rotate, -10);
    expect(parsed.identityStickers.first.x, 84);
    expect(parsed.identityStickers.first.y, 76);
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
