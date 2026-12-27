import { describe, expect, it } from 'vitest'
import {
  isSafePassportStickerUrl,
  normalizePassportTagline,
  parsePassportAppearance,
  parsePassportPhotos,
  PASSPORT_SLOTS,
  placeStickerInSlot,
} from './passportAppearance'

describe('passportAppearance', () => {
  it('validates sticker URLs strictly', () => {
    expect(isSafePassportStickerUrl('/stickers/cats/meme-vi/cat-01-curious.webp')).toBe(true)
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/sovi-hi.webp')).toBe(true)
    expect(isSafePassportStickerUrl('/stickers/../secret.png')).toBe(false)
    expect(isSafePassportStickerUrl('https://evil.example/a.png')).toBe(false)
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/bad.svg')).toBe(false)
  })

  it('snaps placements to 4 inside-page slots and drops cover/unknown/duplicate slots', () => {
    expect(PASSPORT_SLOTS).toHaveLength(4)
    const parsed = parsePassportAppearance({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: '  Đi   khắp   Việt Nam  ',
      stickers: [
        { id: 'cover-tl', url: '/stickers/cats/meme-vi/cat-05-smirk.webp' },
        { id: 'id-tr', url: '/stickers/cats/meme-vi/cat-05-smirk.webp', target: 'cover', x: 99, y: 99, scale: 5, rotate: 90 },
        { id: 'id-tr', url: '/stickers/sovi/clean/sovi-ok.webp' },
        { id: 'prov-br', url: '/stickers/sovi/clean/sovi-hi.webp' },
      ],
    })
    expect(parsed).toEqual({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: 'Đi khắp Việt Nam',
      stickers: [
        { id: 'id-tr', url: '/stickers/cats/meme-vi/cat-05-smirk.webp', target: 'identity', x: 84, y: 22, scale: 0.85, rotate: 8 },
        { id: 'prov-br', url: '/stickers/sovi/clean/sovi-hi.webp', target: 'provinces', x: 76, y: 76, scale: 0.9, rotate: 8 },
      ],
    })
  })

  it('replaces an existing sticker when sticking into the same inside slot', () => {
    const first = placeStickerInSlot([], 'ctry-br', '/stickers/sovi/clean/sovi-hi.webp')
    const second = placeStickerInSlot(first, 'ctry-br', '/stickers/cats/meme-vi/cat-04-blank.webp')
    expect(second).toHaveLength(1)
    expect(second[0]?.url).toBe('/stickers/cats/meme-vi/cat-04-blank.webp')
    expect(normalizePassportTagline('a'.repeat(180))).toHaveLength(140)
    expect(parsePassportAppearance(null)).toBeUndefined()
  })

  it('parses up to 4 unique passport photos sorted by slot', () => {
    expect(parsePassportPhotos([
      { slot: 3, caption: '  Hội An  ', url: 'https://cdn.example/c.jpg' },
      { slot: 1, caption: 'Hà Nội', url: 'https://cdn.example/a.jpg' },
      { slot: 1, caption: 'dup', url: 'https://cdn.example/dup.jpg' },
      { slot: 5, caption: 'bad', url: 'https://cdn.example/x.jpg' },
      { slot: 2, caption: 'empty', url: '' },
    ])).toEqual([
      { slot: 1, caption: 'Hà Nội', url: 'https://cdn.example/a.jpg' },
      { slot: 3, caption: 'Hội An', url: 'https://cdn.example/c.jpg' },
    ])
  })
})
