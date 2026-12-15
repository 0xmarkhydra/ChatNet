// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import type { Story } from '../types'
import StoryViewer from './StoryViewer'

const audio = vi.hoisted(() => ({ waiting: true, blocked: false, failed: false, retryFromGesture: vi.fn() }))
vi.mock('../hooks/useStoryAudioPlayback', () => ({ useStoryAudioPlayback: () => audio }))
vi.mock('../lib/storyAudioCache', () => ({ preloadStoryAudio: vi.fn(), readStoryMuted: () => false, writeStoryMuted: vi.fn() }))

const story: Story = {
  id: 11, author: 'an', text: 'Story', background: 'indigo',
  createdAt: '2026-11-26T01:00:00Z', expiresAt: '2099-01-01T00:00:00Z',
  music: { provider: 'jamendo', trackId: '11', start: 0, duration: 10, title: 'Track', artist: 'Artist' },
}
let root: Root
let host: HTMLDivElement
const close = vi.fn()
const render = () => act(async () => root.render(<StoryViewer mode="highlight" title="Highlight" activeStory={story} stories={[story]} setActiveStoryId={close} />))
const advance = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms) })
const progress = () => Number.parseFloat(host.querySelector<HTMLElement>('[role="progressbar"] span[style]')?.style.width ?? '0')
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.useFakeTimers()
  close.mockClear()
  audio.waiting = true
  audio.failed = false
  audio.blocked = false
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})
it('advances the story while audio is loading and keeps progress when audio fails', async () => {
  await render()
  await advance(2000)
  expect(progress()).toBeGreaterThan(10)
  const before = progress()
  audio.waiting = false
  audio.failed = true
  await render()
  await advance(2000)
  expect(progress()).toBeGreaterThan(before + 10)
  await advance(6500)
  expect(close).toHaveBeenCalledWith(null)
})
it('advances without sound if autoplay is blocked', async () => {
  audio.waiting = false
  audio.blocked = true
  await render()
  await advance(2000)
  expect(progress()).toBeGreaterThan(10)
})
