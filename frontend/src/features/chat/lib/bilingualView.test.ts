// @vitest-environment jsdom
import { afterEach, describe, expect, it } from 'vitest'
import { isBilingualView, setBilingualView } from './bilingualView'

afterEach(() => localStorage.clear())

describe('bilingual view switch', () => {
  it('is off until turned on, per conversation and per account', () => {
    expect(isBilingualView(1, 10)).toBe(false)
    setBilingualView(1, 10, true)
    expect(isBilingualView(1, 10)).toBe(true)
    expect(isBilingualView(1, 11)).toBe(false)
    expect(isBilingualView(2, 10)).toBe(false)
  })

  it('turns off and forgets the conversation', () => {
    setBilingualView(1, 10, true)
    setBilingualView(1, 10, false)
    expect(isBilingualView(1, 10)).toBe(false)
    expect(localStorage.getItem('chatnet-bilingual-view:1')).toBeNull()
  })

  it('ignores stored junk', () => {
    localStorage.setItem('chatnet-bilingual-view:1', '{"10":"yes","x":true}')
    expect(isBilingualView(1, 10)).toBe(false)
    localStorage.setItem('chatnet-bilingual-view:1', 'not json')
    expect(isBilingualView(1, 10)).toBe(false)
  })
})
