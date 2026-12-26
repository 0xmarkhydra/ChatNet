import { describe, expect, it } from 'vitest'
import {
  matchCatalogSticker,
  resolveStickerImage,
  resolveStickerLabel,
  safeStickerUrl,
  soviFallbackPack,
} from './soviStickers'

describe('soviStickers', () => {
  it('contains 16 stickers and 8 memes with unique slugs', () => {
    const items = soviFallbackPack.stickers
    expect(items.filter(i => i.kind === 'sticker')).toHaveLength(16)
    expect(items.filter(i => i.kind === 'meme')).toHaveLength(8)
    expect(new Set(items.map(i => i.slug)).size).toBe(24)
  })

  it('allows only local /stickers/ or https URLs', () => {
    expect(safeStickerUrl('/stickers/sovi/clean/sovi-hi.webp')).toBe('/stickers/sovi/clean/sovi-hi.webp')
    expect(safeStickerUrl('https://cdn.example.com/a.webp')).toBe('https://cdn.example.com/a.webp')
    expect(safeStickerUrl('javascript:alert(1)')).toBeNull()
    expect(safeStickerUrl('/stickers/../secret')).toBeNull()
    expect(safeStickerUrl('http://insecure.example.com/a.webp')).toBeNull()
  })

  it('resolves locale labels, meme captions, and accent-insensitive search', () => {
    const meme = soviFallbackPack.stickers.find(i => i.slug === 'meme-this-is-fine')!
    expect(resolveStickerLabel(meme, 'vi')).toBe('Mọi chuyện vẫn ổn')
    expect(resolveStickerLabel(meme, 'en-US')).toBe('This is fine')
    expect(resolveStickerImage(meme, false)).toBe('/stickers/sovi/clean/meme-this-is-fine.webp')
    expect(resolveStickerImage(meme, true)).toBe('/stickers/sovi/meme-vi/meme-this-is-fine.webp')
    expect(matchCatalogSticker(meme, 'chuyen van on')).toBe(true)
    expect(matchCatalogSticker(meme, 'zzzz-missing')).toBe(false)
  })
})
