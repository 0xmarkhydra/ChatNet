// @vitest-environment jsdom
import { act, useEffect } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { resolveStoryMusicBatch } from '../api/musicProvider'
import { preloadStoryAudio, startPreparedStoryAudio, takeStoryAudio, clearStoryAudioRuntime } from '../lib/storyAudioCache'
import type { StoryMusic } from '../types'
import { useStoryAudioPlayback } from './useStoryAudioPlayback'

vi.mock('../api/musicProvider', () => ({ resolveStoryMusicBatch: vi.fn() }))
const resolve = vi.mocked(resolveStoryMusicBatch)
const created: FakeAudio[] = []
class FakeAudio extends EventTarget {
  src = ''
  preload = ''
  currentTime = 0
  readyState = 4
  paused = true
  static blockNext = false
  static bufferNext = false
  constructor() { super(); created.push(this) }
  getAttribute(name: string) { return name === 'src' ? this.src || null : null }
  removeAttribute(name: string) { if (name === 'src') this.src = '' }
  load = vi.fn(() => { this.currentTime = 0 })
  pause = vi.fn(() => {
    if (!this.paused) { this.paused = true; this.dispatchEvent(new Event('pause')) }
  })
  play = vi.fn(async () => {
    if (FakeAudio.blockNext) { FakeAudio.blockNext = false; throw new DOMException('blocked', 'NotAllowedError') }
    this.paused = false
    if (FakeAudio.bufferNext) {
      FakeAudio.bufferNext = false
      this.readyState = 2
      this.dispatchEvent(new Event('waiting'))
    } else {
      this.readyState = 4
      this.dispatchEvent(new Event('playing'))
    }
  })
}
const music = (trackId: string): StoryMusic => ({ provider: 'jamendo', trackId, start: 12, duration: 10, title: 'Track', artist: 'Artist' })
let root: Root
let host: HTMLDivElement
let state: ReturnType<typeof useStoryAudioPlayback>
const elapsed = { current: 0 }
function Harness({ id, track, paused = false, muted = false }: { id: number; track: StoryMusic; paused?: boolean; muted?: boolean }) {
  const playback = useStoryAudioPlayback(id, track, paused, muted, elapsed)
  useEffect(() => { state = playback }, [playback])
  return null
}
const render = (id: number, track: StoryMusic, paused = false, muted = false) => act(async () => root.render(<Harness id={id} track={track} paused={paused} muted={muted} />))
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('Audio', FakeAudio)
  vi.useFakeTimers()
  resolve.mockReset()
  resolve.mockImplementation(async ids => new Map(ids.map(id => [id, 'https://example.test/' + id + '.mp3'])))
  created.length = 0
  FakeAudio.blockNext = false
  FakeAudio.bufferNext = false
  elapsed.current = 0
  const storage = new Map<string, string>()
  vi.stubGlobal('localStorage', { getItem: (key: string) => storage.get(key) ?? null, setItem: (key: string, value: string) => storage.set(key, value) })
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  clearStoryAudioRuntime()
  await act(async () => {})
  vi.clearAllTimers()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

describe('story audio', () => {
  it('deduplicates URLs and hands off the preloaded audio from the open gesture', async () => {
    const track = music('cache-test')
    preloadStoryAudio(track)
    preloadStoryAudio(track)
    await act(async () => {})
    const prepared = created[0]
    startPreparedStoryAudio(track)
    await render(1, track)
    expect(resolve).toHaveBeenCalledTimes(1)
    expect(created).toHaveLength(1)
    expect(prepared.play).toHaveBeenCalledTimes(1)
    expect(state.waiting).toBe(false)
    prepared.currentTime = 15
    expect(state.getElapsed()).toBe(3000)
    await render(1, track, true)
    expect(prepared.paused).toBe(true)
    await render(1, track)
    expect(prepared.paused).toBe(false)
  })

  it('batches distinct visible tracks in one request and reuses one active player', async () => {
    const first = music('batch-a'), second = music('batch-b')
    preloadStoryAudio(first)
    preloadStoryAudio(second)
    await act(async () => {})
    expect(resolve).toHaveBeenCalledTimes(1)
    expect(resolve.mock.calls[0][0]).toEqual(['batch-a', 'batch-b'])
    await render(10, first)
    const player = created[0]
    await render(11, second)
    expect(player.src).toBe('https://example.test/batch-b.mp3')
    expect(player.paused).toBe(false)
    expect(created[1].paused).toBe(true)
    expect(resolve).toHaveBeenCalledTimes(1)
  })

  it('skips speculative audio on Data Saver but still plays an explicitly opened Story', async () => {
    const original = Object.getOwnPropertyDescriptor(navigator, 'connection')
    Object.defineProperty(navigator, 'connection', { configurable: true, value: { saveData: true, effectiveType: '2g' } })
    try {
      const track = music('save-data')
      preloadStoryAudio(track, 'intent')
      expect(created).toHaveLength(0)
      await render(12, track)
      expect(created).toHaveLength(1)
      expect(created[0].paused).toBe(false)
    } finally {
      if (original) Object.defineProperty(navigator, 'connection', original)
      else Reflect.deleteProperty(navigator, 'connection')
    }
  })

  it('tracks audio buffering and aligns with the independent story clock', async () => {
    FakeAudio.bufferNext = true
    const track = music('buffer-test')
    await render(2, track)
    const audio = created[0]
    expect(state.waiting).toBe(true)
    expect(state.getElapsed()).toBeUndefined()
    elapsed.current = 1000
    await act(async () => { audio.readyState = 4; audio.currentTime = 13; audio.dispatchEvent(new Event('playing')) })
    expect(state.waiting).toBe(false)
    expect(state.getElapsed()).toBe(1000)
    await act(async () => { audio.readyState = 2; audio.dispatchEvent(new Event('waiting')) })
    expect(state.waiting).toBe(true)
    await act(async () => { audio.readyState = 4; audio.dispatchEvent(new Event('playing')) })
    expect(state.waiting).toBe(false)
  })

  it('recovers from autoplay denial on a user gesture', async () => {
    FakeAudio.blockNext = true
    await render(3, music('blocked-test'))
    expect(state.blocked).toBe(true)
    expect(state.waiting).toBe(false)
    await act(async () => state.retryFromGesture())
    expect(state.blocked).toBe(false)
    expect(created[0].paused).toBe(false)
  })

  it('ignores old URL responses when changing story rapidly and disposes prior media', async () => {
    let finish!: (urls: Map<string, string>) => void
    resolve.mockImplementationOnce(() => new Promise<Map<string, string>>(resolve => { finish = resolve }))
    await render(4, music('slow-test'))
    const old = created[0]
    await render(5, music('new-test'))
    await act(async () => finish(new Map([['slow-test', 'https://example.test/slow.mp3']])))
    expect(old.src).toBe('https://example.test/new-test.mp3')
    expect(old.play).toHaveBeenCalledTimes(1)
    expect(old.load).toHaveBeenCalled()
    expect(created).toHaveLength(1)
    expect(old.paused).toBe(false)
  })

  it('stops waiting after eight seconds and does not play a late response', async () => {
    let finish!: (urls: Map<string, string>) => void
    resolve.mockImplementationOnce(() => new Promise<Map<string, string>>(resolve => { finish = resolve }))
    await render(6, music('timeout-test'))
    expect(state.waiting).toBe(true)
    await act(async () => { await vi.advanceTimersByTimeAsync(8000) })
    expect(state.failed).toBe(true)
    expect(state.waiting).toBe(false)
    await act(async () => finish(new Map([['timeout-test', 'https://example.test/late.mp3']])))
    expect(created[0].play).not.toHaveBeenCalled()
    expect(state.failed).toBe(true)
    await act(async () => state.retryFromGesture())
    expect(state.failed).toBe(false)
    expect(created).toHaveLength(1)
    expect(created[0].paused).toBe(false)
  })

  it('starts late audio at the current story offset, without restarting the story', async () => {
    let finish!: (urls: Map<string, string>) => void
    resolve.mockImplementationOnce(() => new Promise<Map<string, string>>(resolve => { finish = resolve }))
    await render(7, music('late-sync-test'))
    elapsed.current = 3500
    await act(async () => finish(new Map([['late-sync-test', 'https://example.test/late-sync.mp3']])))
    expect(created[0].currentTime).toBe(15.5)
    expect(created[0].paused).toBe(false)
    expect(state.waiting).toBe(false)
  })

  it('refreshes a failed stream once and does not retry indefinitely', async () => {
    const track = music('refresh-test')
    await render(8, track)
    await act(async () => created[0].dispatchEvent(new Event('error')))
    await act(async () => { await vi.advanceTimersByTimeAsync(200) })
    expect(resolve).toHaveBeenCalledTimes(2)
    expect(created[0].load).toHaveBeenCalled()
    expect(resolve.mock.calls[0][2]).toBe('mp31')
    expect(resolve.mock.calls[1][2]).toBe('mp32')
    expect(created).toHaveLength(1)
    expect(created[0].paused).toBe(false)
    await act(async () => created[0].dispatchEvent(new Event('error')))
    await act(async () => { await vi.advanceTimersByTimeAsync(1000) })
    expect(resolve).toHaveBeenCalledTimes(2)
    expect(state.failed).toBe(true)
  })

  it('releases speculative audio when its TTL expires without another story interaction', async () => {
    const track = music('expiry-test')
    preloadStoryAudio(track, 'intent')
    await act(async () => {})
    expect(created[0].src).not.toBe('')
    await act(async () => { await vi.advanceTimersByTimeAsync(120000) })
    expect(created[0].src).toBe('')
    expect(created[0].load).toHaveBeenCalled()
    await render(90, track)
    expect(resolve).toHaveBeenCalledTimes(2)
    expect(created[1].paused).toBe(false)
  })
  it('does not release an adopted player when the original preload timer expires', async () => {
    const track = music('active-ttl-test')
    preloadStoryAudio(track)
    await act(async () => {})
    await render(91, track)
    await act(async () => { await vi.advanceTimersByTimeAsync(120000) })
    expect(created[0].src).not.toBe('')
    expect(created[0].paused).toBe(false)
  })

  it('stops an abandoned click handoff and reuses the cached track URL', async () => {
    const track = music('handoff-test')
    preloadStoryAudio(track)
    await act(async () => {})
    startPreparedStoryAudio(track)
    await act(async () => { await vi.advanceTimersByTimeAsync(500) })
    expect(created[0].paused).toBe(true)
    const entry = takeStoryAudio(track)
    expect(entry.audio).toBe(created[0])
    entry.dispose()
    const replay = takeStoryAudio(track)
    await replay.ready
    expect(resolve).toHaveBeenCalledTimes(1)
    replay.dispose()
  })
})
