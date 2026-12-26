import { describe, expect, it } from 'vitest'
import {
  isSafePassportStickerUrl,
  normalizePassportTagline,
  parsePassportAppearance,
} from './passportAppearance'

describe('passportAppearance', () => {
  it('validates sticker URLs strictly', () => {
    expect(isSafePassportStickerUrl('/stickers/cats/meme-vi/cat-01-curious.webp')).toBe(true)
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/sovi-hi.webp')).toBe(true)
    expect(isSafePassportStickerUrl('/stickers/../secret.png')).toBe(false)
    expect(isSafePassportStickerUrl('https://evil.example/a.png')).toBe(false)
    expect(isSafePassportStickerUrl('/stickers/sovi/clean/bad.svg')).toBe(false)
  })

  it('parses and clamps appearance safely', () => {
    const parsed = parsePassportAppearance({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: '  Đi   khắp   Việt Nam  ',
      stickers: [
        { id: 'st-1', url: '/stickers/cats/meme-vi/cat-01-curious.webp', target: 'cover', x: 150, y: -20, scale: 4, rotate: 99 },
        { id: 'bad-url', url: 'https://evil.example/x.png', target: 'cover', x: 50, y: 50, scale: 1, rotate: 0 },
        { id: 'st-1', url: '/stickers/sovi/clean/sovi-ok.webp', target: 'identity', x: 50, y: 50, scale: 1, rotate: 0 },
        { id: 'st-2', url: '/stickers/sovi/clean/sovi-hi.webp', target: 'identity', x: 30, y: 70, scale: 0, rotate: -10 },
      ],
    })
    expect(parsed).toEqual({
      designId: '01',
      material: 'fabric',
      foil: 'gold',
      tagline: 'Đi khắp Việt Nam',
      stickers: [
        { id: 'st-1', url: '/stickers/cats/meme-vi/cat-01-curious.webp', target: 'cover', x: 92, y: 8, scale: 1.6, rotate: 45 },
        { id: 'st-2', url: '/stickers/sovi/clean/sovi-hi.webp', target: 'identity', x: 30, y: 70, scale: 1, rotate: -10 },
      ],
    })
  })

  it('clamps taglines to 40 characters and rejects non-objects', () => {
    expect(normalizePassportTagline('a'.repeat(60))).toHaveLength(40)
    expect(parsePassportAppearance(null)).toBeUndefined()
  })
})
