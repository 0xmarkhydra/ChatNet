import { describe, expect, it } from 'vitest'
import {
  isSafePassportStickerUrl,
  normalizePassportTagline,
  parsePassportAppearance,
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

  it('snaps placements to canonical fixed slots and drops unknown/duplicate slots', () => {
    expect(PASSPORT_SLOTS).toHaveLength(6)
    const parsed = parsePassportAppearance({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: '  Đi   khắp   Việt Nam  ',
      stickers: [
        { id: 'cover-tl', url: '/stickers/cats/meme-vi/cat-01-curious.webp', target: 'identity', x: 99, y: 99, scale: 5, rotate: 90 },
        { id: 'free-slot', url: '/stickers/sovi/clean/sovi-ok.webp', target: 'cover', x: 50, y: 50, scale: 1, rotate: 0 },
        { id: 'cover-tl', url: '/stickers/sovi/clean/sovi-ok.webp', target: 'cover', x: 50, y: 50, scale: 1, rotate: 0 },
        { id: 'id-br', url: '/stickers/sovi/clean/sovi-hi.webp', target: 'cover', x: 0, y: 0, scale: 0, rotate: 0 },
      ],
    })
    expect(parsed).toEqual({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: 'Đi khắp Việt Nam',
      stickers: [
        { id: 'cover-tl', url: '/stickers/cats/meme-vi/cat-01-curious.webp', target: 'cover', x: 18, y: 16, scale: 0.9, rotate: -10 },
        { id: 'id-br', url: '/stickers/sovi/clean/sovi-hi.webp', target: 'identity', x: 84, y: 76, scale: 0.85, rotate: -7 },
      ],
    })
  })

  it('replaces an existing sticker when sticking into the same slot', () => {
    const first = placeStickerInSlot([], 'cover-tr', '/stickers/sovi/clean/sovi-hi.webp')
    const second = placeStickerInSlot(first, 'cover-tr', '/stickers/cats/meme-vi/cat-04-blank.webp')
    expect(second).toHaveLength(1)
    expect(second[0]?.url).toBe('/stickers/cats/meme-vi/cat-04-blank.webp')
    expect(normalizePassportTagline('a'.repeat(60))).toHaveLength(40)
    expect(parsePassportAppearance(null)).toBeUndefined()
  })
})
