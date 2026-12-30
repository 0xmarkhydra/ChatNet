// @vitest-environment jsdom
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  APPEARANCE_KEY,
  applyAppearance,
  readAppearance,
  resolveAppearance,
  saveAppearance,
  watchAppearance,
} from './appearance'

function mockSystem(dark: boolean) {
  const listeners = new Set<() => void>()
  const media = {
    matches: dark,
    addEventListener: (_: string, fn: () => void) => listeners.add(fn),
    removeEventListener: (_: string, fn: () => void) => listeners.delete(fn),
  }
  vi.stubGlobal('matchMedia', vi.fn(() => media))
  return {
    flip(next: boolean) {
      media.matches = next
      listeners.forEach((fn) => fn())
    },
  }
}

describe('appearance', () => {
  beforeEach(() => {
    localStorage.clear()
    delete document.documentElement.dataset.theme
  })
  afterEach(() => vi.unstubAllGlobals())

  it('defaults to following the system', () => {
    mockSystem(true)
    expect(readAppearance()).toBe('system')
    expect(resolveAppearance('system')).toBe('dark')
    expect(resolveAppearance('light', true)).toBe('light')
  })

  it('saves a choice and applies it to <html> at once', () => {
    mockSystem(false)
    saveAppearance('dark')
    expect(localStorage.getItem(APPEARANCE_KEY)).toBe('dark')
    expect(document.documentElement.dataset.theme).toBe('dark')
    saveAppearance('system')
    expect(localStorage.getItem(APPEARANCE_KEY)).toBeNull()
    expect(document.documentElement.dataset.theme).toBe('light')
  })

  it('follows the device only while set to system', () => {
    const system = mockSystem(false)
    const stop = watchAppearance()
    expect(document.documentElement.dataset.theme).toBe('light')
    system.flip(true)
    expect(document.documentElement.dataset.theme).toBe('dark')
    saveAppearance('light')
    system.flip(false)
    system.flip(true)
    expect(document.documentElement.dataset.theme).toBe('light')
    stop()
  })

  it('ignores an unknown saved value', () => {
    mockSystem(false)
    localStorage.setItem(APPEARANCE_KEY, 'sepia')
    expect(readAppearance()).toBe('system')
    expect(applyAppearance()).toBe('light')
  })
})
