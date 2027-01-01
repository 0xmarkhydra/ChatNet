import { describe, expect, it } from 'vitest'
import {
  defaultStickerPacks,
  matchCatalogSticker,
  resolveStickerImage,
  resolveStickerLabel,
  safeStickerUrl,
  soviFallbackPack,
  suggestCatalogStickers,
} from './soviStickers'

describe('soviStickers', () => {
  it('contains 6 packs with 78 unique stickers and memes', () => {
    const all = defaultStickerPacks.flatMap(p => p.stickers)
    expect(defaultStickerPacks).toHaveLength(6)
    expect(all).toHaveLength(78)
    expect(new Set(all.map(i => i.slug)).size).toBe(78)
    expect(soviFallbackPack.stickers.filter(i => i.kind === 'meme')).toHaveLength(8)
    const cats = defaultStickerPacks.find(p => p.slug === 'real-cats')
    expect(cats?.stickers).toHaveLength(30)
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

  it('suggests relevant Zalo/TikTok stickers for Vietnamese drafts', () => {
    const boss = suggestCatalogStickers(defaultStickerPacks, 'dạ sếp em nhận ạ', new Set(), 4)
    expect(boss[0]?.slug).toBe('work-yes-boss')
    const hungry = suggestCatalogStickers(defaultStickerPacks, 'tối nay đói bụng quá', new Set(), 4)
    expect(hungry[0]?.slug).toBe('daily-hungry')
    const tiktok = suggestCatalogStickers(defaultStickerPacks, 'ủa alo chuyện gì vậy', new Set(), 4)
    expect(tiktok[0]?.slug).toBe('slang-alo')
    const cat = suggestCatalogStickers(defaultStickerPacks, 'não trống rỗng quá', new Set(), 4)
    expect(cat[0]?.slug).toBe('cat-04-blank')
    expect(resolveStickerImage(cat[0]!, false)).toBe('/stickers/cats/clean/cat-04-blank.webp')
    expect(resolveStickerImage(cat[0]!, true)).toBe('/stickers/cats/meme-vi/cat-04-blank.webp')
    expect(suggestCatalogStickers(defaultStickerPacks, '/help', new Set(), 4)).toEqual([])
  })

  it('requires a complete, relevant phrase', () => {
    for (const draft of ['em đang ở nhà', 'cho mình hỏi', 'doi', 'hungr', '/hello', 'xyz']) {
      expect(suggestCatalogStickers(defaultStickerPacks, draft)).toEqual([])
    }
    expect(suggestCatalogStickers(defaultStickerPacks, 'mình đói bụng quá').map(item => item.slug))
      .toContain('daily-hungry')
    expect(suggestCatalogStickers(defaultStickerPacks, '你好').map(item => item.slug)).toContain('sovi-hi')
  })
})
