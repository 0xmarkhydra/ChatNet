import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/profile/models/passport_appearance.dart';

void main() {
  test('snaps placements to 4 inside-page slots and drops cover slots', () {
    final parsed = PassportAppearance.fromJson({
      'designId': '01',
      'material': 'fabric',
      'foil': 'gold',
      'tagline': '  Đi   khắp   Việt Nam  ',
      'stickers': [
        {
          'id': 'cover-tl',
          'url': '/stickers/cats/meme-vi/cat-05-smirk.webp',
        },
        {
          'id': 'id-tr',
          'url': '/stickers/cats/meme-vi/cat-05-smirk.webp',
          'target': 'cover',
          'x': 200,
          'y': -5,
          'scale': 3,
          'rotate': 90,
        },
        {
          'id': 'id-tr',
          'url': '/stickers/sovi/clean/sovi-ok.webp',
        },
        {
          'id': 'prov-br',
          'url': '/stickers/sovi/clean/sovi-hi.webp',
        },
      ],
    });

    expect(parsed, isNotNull);
    expect(parsed!.designId, '01');
    expect(parsed.material, 'fabric');
    expect(parsed.foil, PassportFoil.gold);
    expect(parsed.tagline, 'Đi khắp Việt Nam');
    expect(parsed.stickersFor('identity').length, 1);
    expect(parsed.stickersFor('provinces').length, 1);
    expect(parsed.stickersFor('identity').first.x, 84);
    expect(parsed.stickersFor('identity').first.y, 22);
    expect(parsed.stickersFor('provinces').first.x, 76);
    expect(parsed.stickersFor('provinces').first.y, 76);
    expect(
      parsed.stickersFor('identity').first.assetPath,
      'assets/stickers/cats/meme-vi/cat-05-smirk.webp',
    );
  });

  test('rejects unsafe sticker URLs', () {
    expect(isSafePassportStickerUrl('/stickers/../secret.png'), isFalse);
    expect(isSafePassportStickerUrl('https://cdn.example/a.png'), isFalse);
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/bad.svg'), isFalse);
    expect(
      isSafePassportStickerUrl('/stickers/cats/meme-vi/cat-05-smirk.webp'),
      isTrue,
    );
  });
}
