import { describe, expect, it } from 'vitest'
import { isGiphyMedia, parseGiphyItems } from './giphy'

const cdn = 'https://media1.giphy.com/media/demo/'
const images = {
  fixed_width_small: { url: cdn + '100.gif' },
  original: { url: cdn + 'giphy.gif' },
  fixed_width_small_still: { url: cdn + '100_s.gif' },
  original_still: { url: cdn + 'giphy_s.gif' },
}

describe('online sticker media', () => {
  it('uses provider-supplied animated and still URLs without changing them', () => {
    expect(parseGiphyItems({ data: [{ id: 'demo', title: 'Cat', images }] })).toEqual([{
      id: 'demo', title: 'Cat', preview: cdn + '100.gif', url: cdn + 'giphy.gif',
      stillPreview: cdn + '100_s.gif', stillUrl: cdn + 'giphy_s.gif',
    }])
  })
  it('rejects untrusted media and leaves absent still renditions unavailable', () => {
    expect(isGiphyMedia('https://media.giphy.com.evil.example/a.gif')).toBe(false)
    expect(isGiphyMedia('http://media.giphy.com/a.gif')).toBe(false)
    expect(isGiphyMedia('https://user:pass@media.giphy.com/a.gif')).toBe(false)
    expect(parseGiphyItems({ data: [{ id: 'demo', title: 'Cat', images: { ...images, original: { url: 'https://evil.example/a.gif' } } }] })).toEqual([])
    expect(parseGiphyItems({ data: [{ id: 'demo', title: 'Cat', images: { ...images, original_still: undefined } }] })[0]?.stillUrl).toBeUndefined()
  })
})
