// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import StoryRouteStatus from './StoryRouteStatus'

describe('Story route fallback', () => {
  it('keeps the viewer stage stable, exposes retry only on error, and supports closing during load', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const onClose = vi.fn()
    const onRetry = vi.fn()
    const render = (state: 'loading' | 'ready' | 'error') => act(async () => root.render(<StoryRouteStatus state={state} onClose={onClose} onRetry={onRetry} />))
    try {
      await render('loading')
      const stage = host.querySelector('[data-slot="story-route-stage"]')
      expect(stage).not.toBeNull()
      expect(host.querySelectorAll('[data-slot="skeleton"]')).toHaveLength(4)
      expect(host.querySelector('[aria-busy="true"]')).not.toBeNull()
      expect(host.querySelectorAll('button')).toHaveLength(2)
      await act(async () => host.querySelector('[role="dialog"]')!.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(onClose).toHaveBeenCalledOnce()
      await render('error')
      expect(host.querySelector('[data-slot="story-route-stage"]')).toBe(stage)
      expect(host.querySelector('[aria-busy="true"]')).toBeNull()
      await act(async () => host.querySelector<HTMLButtonElement>('[data-slot="button"]')!.click())
      expect(onRetry).toHaveBeenCalledOnce()
      await render('ready')
      expect(host.querySelector('[data-slot="story-route-stage"]')).toBe(stage)
      expect(host.querySelector('[data-slot="button"]')).toBeNull()
      await act(async () => host.querySelector('button')!.click())
      expect(onClose).toHaveBeenCalledTimes(2)
    } finally {
      await act(async () => root.unmount())
      host.remove()
      vi.unstubAllGlobals()
    }
  })
})
