import { describe, expect, it } from 'vitest'
import { DEFAULT_MEME_OPTIONS, hasMemeEdits, MEME_STAMPS, normalizeMemeCaption } from './memeStudio'

describe('memeStudio', () => {
  it('normalizes whitespace and clamps captions to 28 characters', () => {
    expect(normalizeMemeCaption('  gì   cơ?  ')).toBe('gì cơ?')
    expect(normalizeMemeCaption('a'.repeat(40))).toHaveLength(28)
  })

  it('detects whether meme edits are active', () => {
    expect(hasMemeEdits(DEFAULT_MEME_OPTIONS)).toBe(true)
    expect(hasMemeEdits({ dieCutBorder: false, stamp: 'none', caption: '   ' })).toBe(false)
    expect(hasMemeEdits({ dieCutBorder: false, stamp: 'questions', caption: '' })).toBe(true)
    expect(hasMemeEdits({ dieCutBorder: false, stamp: 'none', caption: 'hả?' })).toBe(true)
  })

  it('exposes the 5 quick comic stamps', () => {
    expect(MEME_STAMPS.map(s => s.id)).toEqual(['questions', 'shock', 'hmm', 'anger', 'cool'])
  })
})
