// @vitest-environment jsdom
import { act, useEffect, useRef } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useStoryEditorMusicPreview } from './useStoryEditorMusicPreview'
import type { StoryMusicSelection } from '../components/StoryMusicEditor'

const track: StoryMusicSelection = { provider: 'jamendo', trackId: '123', streamUrl: 'https://example.test/track.mp3', title: 'Track', start: 12, duration: 10 }
let root: Root, host: HTMLElement
let preview: ReturnType<typeof useStoryEditorMusicPreview>
let paused = new WeakMap<HTMLMediaElement, boolean>()
let calls: string[] = []
let rejectNext = false

function Harness({ music = null, video = false, suspended = false, playing = false }: { music?: StoryMusicSelection | null; video?: boolean; suspended?: boolean; playing?: boolean }) {
  const videoRef = useRef<HTMLVideoElement>(null)
  const audioRef = useRef<HTMLAudioElement>(null)
  const state = useStoryEditorMusicPreview(music, suspended, videoRef, playing, audioRef)
  useEffect(() => { preview = state }, [state])
  return <>{video && <video ref={videoRef} />}<audio ref={audioRef} onPause={state.onPause} onPlaying={state.onPlaying} onLoadedMetadata={state.onLoadedMetadata} onTimeUpdate={state.onTimeUpdate}/></>
}
const render = (props: Parameters<typeof Harness>[0] = {}) => act(async () => root.render(<Harness {...props}/>))
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  paused = new WeakMap(); calls = []; rejectNext = false
  vi.spyOn(HTMLMediaElement.prototype, 'paused', 'get').mockImplementation(function (this: HTMLMediaElement) { return paused.get(this) ?? true })
  vi.spyOn(HTMLMediaElement.prototype, 'play').mockImplementation(function (this: HTMLMediaElement) {
    calls.push(this.tagName)
    if (rejectNext) { rejectNext = false; return Promise.reject(new DOMException('Blocked', 'NotAllowedError')) }
    paused.set(this, false)
    return Promise.resolve()
  })
  vi.spyOn(HTMLMediaElement.prototype, 'pause').mockImplementation(function (this: HTMLMediaElement) { paused.set(this, true) })
  vi.spyOn(HTMLMediaElement.prototype, 'load').mockImplementation(() => {})
  host = document.createElement('div')
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  vi.restoreAllMocks()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})
describe('editor music preview', () => {
  it('starts video and selected music synchronously in the Add gesture', async () => {
    await render({video:true, suspended:true})
    const audio = host.querySelector('audio')!
    const video = host.querySelector('video')!
    video.currentTime = 7
    await act(async () => {
      preview.select(track)
      expect(calls).toEqual(['VIDEO','AUDIO'])
      expect(video.currentTime).toBe(0)
      expect(audio.currentTime).toBe(12)
      expect(audio.src).toBe(track.streamUrl)
    })
    await render({music:track,video:true,playing:true})
    expect(audio.paused).toBe(false)
    expect(preview.status).toBe('playing')
    await render({music:track,video:true,suspended:true})
    expect(audio.paused).toBe(true)
  })
  it('keeps the same audio element when adding a song to an image', async () => {
    await render()
    const audio = host.querySelector('audio')!
    await act(async () => preview.select(track))
    await render({music:track})
    expect(host.querySelector('audio')).toBe(audio)
    expect(audio.paused).toBe(false)
    expect(audio.currentTime).toBe(12)
  })
  it('can recover from autoplay denial using the explicit play button', async () => {
    await render()
    rejectNext = true
    await act(async () => preview.select(track))
    await render({music:track})
    expect(preview.status).toBe('blocked')
    await act(async () => preview.toggle())
    expect(preview.status).toBe('playing')
  })
  it('seeks music with video and stops at the selected segment end', async () => {
    await render({video:true})
    await act(async () => preview.select(track))
    await render({music:track,video:true,playing:true})
    const audio = host.querySelector('audio')!, video = host.querySelector('video')!
    video.currentTime = 3
    await act(async () => preview.synchronize())
    expect(audio.currentTime).toBe(15)
    audio.currentTime = 22
    await act(async () => preview.onTimeUpdate())
    expect(audio.paused).toBe(true)
  })
  it('stops indefinite loading and lets the user retry after a stalled media play', async () => {
    vi.useFakeTimers()
    await render()
    const audio = host.querySelector('audio')!
    let resolveLate!: () => void
    vi.spyOn(HTMLMediaElement.prototype, 'play').mockImplementationOnce(function (this: HTMLMediaElement) {
      paused.set(this, false)
      return new Promise<void>(resolve => { resolveLate = resolve })
    })
    // Local file-like source avoids the provider retry and exercises the media play deadline.
    const local = { ...track, provider: undefined }
    await act(async () => preview.select(local))
    await render({music: local})
    expect(preview.status).toBe('loading')
    await act(async () => { await vi.advanceTimersByTimeAsync(8000) })
    expect(preview.status).toBe('error')
    expect(audio.paused).toBe(true)
    await act(async () => resolveLate())
    expect(preview.status).toBe('error')
    await act(async () => preview.toggle())
    expect(preview.status).toBe('playing')
  })
  it('does not report playback after the video has already passed the music segment', async () => {
    await render({video:true})
    await act(async () => preview.select(track))
    await render({music:track,video:true,playing:true})
    const video = host.querySelector('video')!
    Object.defineProperty(video, 'readyState', { configurable: true, value: 4 })
    video.currentTime = 12
    await act(async () => host.querySelector('audio')!.dispatchEvent(new Event('playing')))
    expect(host.querySelector('audio')!.paused).toBe(true)
  })
})
