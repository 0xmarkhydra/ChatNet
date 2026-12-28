// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest'
import { detailsColumnDefault, rememberDetailsColumn } from './detailsColumn'

function screen(wide: boolean) {
  window.matchMedia = vi.fn().mockReturnValue({ matches: wide }) as unknown as typeof window.matchMedia
}

afterEach(() => localStorage.clear())

describe('details column', () => {
  it('opens by itself on wide screens only', () => {
    screen(true)
    expect(detailsColumnDefault()).toBe(true)
    screen(false)
    expect(detailsColumnDefault()).toBe(false)
  })

  it('stays closed once the person closes it, and comes back when they reopen it', () => {
    screen(true)
    rememberDetailsColumn(false)
    expect(detailsColumnDefault()).toBe(false)
    rememberDetailsColumn(true)
    expect(detailsColumnDefault()).toBe(true)
  })

  it('ignores closing on a narrow screen, where it never opens by itself', () => {
    screen(false)
    rememberDetailsColumn(false)
    screen(true)
    expect(detailsColumnDefault()).toBe(true)
  })
})
