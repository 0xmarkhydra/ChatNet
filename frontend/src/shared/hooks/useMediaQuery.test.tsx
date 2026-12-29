// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useMediaQuery } from './useMediaQuery'

;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true

function Probe() {
  return <span>{useMediaQuery('(min-width: 761px)') ? 'desktop' : 'phone'}</span>
}

afterEach(() => { document.body.innerHTML = '' })

describe('useMediaQuery', () => {
  it('is false without matchMedia', () => {
    const original = window.matchMedia
    // @ts-expect-error simulate a browser without matchMedia
    delete window.matchMedia
    const host = document.createElement('div')
    act(() => createRoot(host).render(<Probe />))
    expect(host.textContent).toBe('phone')
    window.matchMedia = original
  })

  it('follows the query as it changes', () => {
    let matches = true
    const listeners = new Set<() => void>()
    window.matchMedia = vi.fn(() => ({
      get matches() { return matches },
      addEventListener: (_: string, listener: () => void) => listeners.add(listener),
      removeEventListener: (_: string, listener: () => void) => listeners.delete(listener),
    })) as unknown as typeof window.matchMedia
    const host = document.createElement('div')
    act(() => createRoot(host).render(<Probe />))
    expect(host.textContent).toBe('desktop')
    matches = false
    act(() => listeners.forEach(listener => listener()))
    expect(host.textContent).toBe('phone')
  })
})
