// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import StoryReplyCard, { StoryReplyPreviewProvider, findStoryReplyPreview } from './StoryReplyCard'
import type { Story } from '../../feed'

const renderStory = vi.hoisted(() => vi.fn())
vi.mock('@/shared/i18n/locale', async importOriginal => {
  const original = await importOriginal<typeof import('@/shared/i18n/locale')>()
  return { ...original, useUiTranslation: () => { renderStory(); return original.useUiTranslation() } }
})

const story = (id: number, author = 'peer'): Story => ({
  id, author, authorDisplayName: 'Minh Anh', text: 'Authorized preview', background: 'berry',
  createdAt: '2026-01-01T00:00:00Z', expiresAt: '2099-01-01T00:00:00Z',
})
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('navigator', { onLine: true })
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
})
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllGlobals() })

describe('Story reply previews', () => {
  it('only accepts the exact active Story and author', () => {
    expect(findStoryReplyPreview([story(29)], 29, 'PEER')?.id).toBe(29)
    expect(findStoryReplyPreview([story(29, 'wrong')], 29, 'peer')).toBeUndefined()
    expect(findStoryReplyPreview([{ ...story(29), expiresAt: '2000-01-01T00:00:00Z' }], 29, 'peer')).toBeUndefined()
    expect(findStoryReplyPreview([story(29)], 29, undefined)).toBeUndefined()
  })

  async function mount(request: (path: string, init?: RequestInit) => Promise<Response>, enabled = true) {
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const onOpen = vi.fn()
    await act(async () => root.render(
      <StoryReplyPreviewProvider ids={enabled ? [29, 30, 29] : []} request={request} onOpen={onOpen}>
        <StoryReplyCard storyId={29} mine author="peer" />
        <StoryReplyCard storyId={29} mine={false} author="wrong" />
        <StoryReplyCard storyId={30} mine author="peer" />
      </StoryReplyPreviewProvider>,
    ))
    return {
      host, onOpen,
      cards: () => Array.from(host.querySelectorAll<HTMLElement>('[data-slot="story-reply-card"]')),
      cleanup: async () => { await act(async () => root.unmount()); host.remove() },
    }
  }

  it('uses one list for all cards and rechecks access before opening', async () => {
    const request = vi.fn(async () => Response.json([story(29)]))
    const app = await mount(request)
    try {
      expect(request).toHaveBeenCalledTimes(1)
      expect(request.mock.calls[0]).toEqual(['/api/stories/references?ids=29,30', expect.objectContaining({ cache: 'no-store', signal: expect.any(AbortSignal) })])
      expect(app.cards().map(card => card.dataset.previewState)).toEqual(['ready', 'unavailable', 'unavailable'])
      const button = app.cards()[0].querySelector('button')!
      expect(button.disabled).toBe(false)
      await act(async () => { button.click(); button.click() })
      expect(request).toHaveBeenCalledTimes(2)
      expect(app.onOpen).toHaveBeenCalledOnce()
      expect(app.onOpen).toHaveBeenCalledWith(story(29))
      request.mockResolvedValueOnce(Response.json([]))
      await act(async () => button.click())
      expect(app.onOpen).toHaveBeenCalledOnce()
      expect(app.cards()[0].dataset.previewState).toBe('unavailable')
      expect(button.disabled).toBe(true)
    } finally { await app.cleanup() }
  })

  it('immediately removes previews on privacy changes and rejects an outdated response', async () => {
    const request = vi.fn<() => Promise<Response>>().mockResolvedValueOnce(Response.json([story(29)]))
    let resolveOld!: (response: Response) => void
    request.mockImplementationOnce(() => new Promise(resolve => { resolveOld = resolve }))
    request.mockResolvedValueOnce(Response.json([]))
    const app = await mount(request)
    try {
      await act(async () => { app.cards()[0].querySelector('button')!.click() })
      expect(app.cards()[0].dataset.previewState).toBe('loading')
      await act(async () => window.dispatchEvent(new Event('chatnet:privacy-updated')))
      expect(app.cards()[0].dataset.previewState).toBe('unavailable')
      await act(async () => resolveOld(Response.json([story(29)])))
      expect(app.onOpen).not.toHaveBeenCalled()
      expect(app.cards()[0].dataset.previewState).toBe('unavailable')
    } finally { await app.cleanup() }
  })

  it('does not request or show previews in a blocked timeline', async () => {
    const request = vi.fn(async () => Response.json([story(29)]))
    const app = await mount(request, false)
    try {
      expect(request).not.toHaveBeenCalled()
      expect(app.cards().every(card => card.dataset.previewState === 'unavailable')).toBe(true)
      expect(app.host.querySelector('img')).toBeNull()
    } finally { await app.cleanup() }
  })
})

it('keeps preview consumers stable across 20 unrelated parent renders, while still updating authorization and open callbacks', async () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  const request = vi.fn(async () => Response.json([story(29)]))
  const firstOpen = vi.fn()
  const nextOpen = vi.fn()
  const child = <StoryReplyCard storyId={29} mine author="peer" />
  const children = child
  const render = (tick: number, onOpen = firstOpen, ids = [29]) => act(async () => root.render(
    <StoryReplyPreviewProvider ids={ids} request={request} onOpen={onOpen}>
      {children}<span>{tick}</span>
    </StoryReplyPreviewProvider>
  ))
  try {
    await render(0)
    expect(host.querySelector('[data-preview-state=ready]')).not.toBeNull()
    const initial = renderStory.mock.calls.length
    for (let i = 1; i <= 20; i++) await render(i, nextOpen)
    expect(renderStory.mock.calls.length - initial).toBe(0)
    expect(request).toHaveBeenCalledTimes(1)
    await act(async () => host.querySelector('button')!.click())
    expect(firstOpen).not.toHaveBeenCalled()
    expect(nextOpen).toHaveBeenCalledOnce()
    await render(21, nextOpen, [])
    expect(host.querySelector('[data-preview-state=unavailable]')).not.toBeNull()
    expect(host.querySelector('button')!.disabled).toBe(true)
  } finally { await act(async () => root.unmount()) }
})
