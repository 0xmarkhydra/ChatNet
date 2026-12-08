import { useCallback, useEffect, useRef, useState, type RefObject } from 'react'
import type { StoryMusicSelection } from '../components/StoryMusicEditor'
import { resolveStoryMusicBatch } from '../api/musicProvider'
import { storyAudioPosition } from '../lib/storyTimeline'

type Source = { selection: StoryMusicSelection; url: string; objectUrl?: string; refreshed: boolean }
type Status = 'paused' | 'loading' | 'playing' | 'blocked' | 'error'

/** Own the editor audio element throughout the pick/trim/save flow.
 * Source assignment and play on Add happen in the click, not after React commits.
 */
export function useStoryEditorMusicPreview(
  music: StoryMusicSelection | null, suspended: boolean, videoRef: RefObject<HTMLVideoElement | null>, videoPlaying: boolean, audioRef: RefObject<HTMLAudioElement | null>,
) {
  const sourceRef = useRef<Source | null>(null)
  const operation = useRef(0)
  const request = useRef<AbortController | null>(null)
  const wantsPlay = useRef(true)
  const denied = useRef(false)
  const suspendedRef = useRef(suspended)
  useEffect(() => { suspendedRef.current = suspended }, [suspended])
  const [status, setStatus] = useState<Status>('paused')

  const clear = useCallback(() => {
    ++operation.current
    request.current?.abort()
    request.current = null
    const audio = audioRef.current
    audio?.pause()
    if (audio?.getAttribute('src')) {
      audio.removeAttribute('src')
      audio.load()
    }
    const source = sourceRef.current
    sourceRef.current = null
    if (source?.objectUrl) URL.revokeObjectURL(source.objectUrl)
  }, [audioRef])

  const assign = useCallback((selection: StoryMusicSelection) => {
    const audio = audioRef.current
    if (!audio) return null
    if (sourceRef.current?.selection === selection) return sourceRef.current
    clear()
    denied.current = false
    wantsPlay.current = true
    const objectUrl = selection.file ? URL.createObjectURL(selection.file) : undefined
    const url = objectUrl || selection.streamUrl || ''
    const source: Source = { selection, url, objectUrl, refreshed: false }
    sourceRef.current = source
    if (url) audio.src = url
    return source
  }, [clear, audioRef])

  const pause = useCallback(() => {
    ++operation.current
    audioRef.current?.pause()
  }, [audioRef])

  const offset = useCallback(() => {
    const video = videoRef.current
    return video ? Math.max(0, video.currentTime) : 0
  }, [videoRef])

  const play = useCallback((source: Source, seek = false) => {
    const audio = audioRef.current
    if (!audio || sourceRef.current !== source || !source.url || denied.current || !wantsPlay.current) return
    const target = storyAudioPosition(source.selection.start, source.selection.duration, offset())
    if (target === undefined) { pause(); return }
    if ((seek && Math.abs(audio.currentTime - target) > .15) || audio.currentTime < source.selection.start || audio.currentTime >= source.selection.start + source.selection.duration) audio.currentTime = target
    if (!audio.paused) return
    const token = ++operation.current
    void audio.play().then(() => {
      if (token === operation.current && sourceRef.current === source && !audio.paused) setStatus('playing')
    }).catch(error => {
      if (token !== operation.current || sourceRef.current !== source || error?.name === 'AbortError') return
      denied.current = true
      setStatus(error?.name === 'NotAllowedError' ? 'blocked' : 'error')
    })
  }, [offset, pause, audioRef])

  const refresh = useCallback(async (source: Source) => {
    const { selection } = source
    if (source.refreshed || selection.provider !== 'jamendo' || !selection.trackId || selection.file) {
      await Promise.resolve()
      if (sourceRef.current === source) { denied.current = true; setStatus('error') }
      return
    }
    source.refreshed = true
    request.current?.abort()
    const controller = new AbortController()
    request.current = controller
    const timeout = window.setTimeout(() => controller.abort(), 8000)
    try {
      const urls = await resolveStoryMusicBatch([selection.trackId], controller.signal, source.url ? 'mp32' : 'mp31')
      if (sourceRef.current !== source) return
      if (controller.signal.aborted) throw new Error('Story music resolution timed out')
      const url = urls.get(selection.trackId)
      const audio = audioRef.current
      if (!url || !audio) throw new Error('Story music unavailable')
      source.url = url
      audio.src = url
      denied.current = false
      if (!suspendedRef.current && !videoRef.current?.paused) play(source, true)
    } catch {
      if (sourceRef.current === source && request.current === controller) { denied.current = true; setStatus('error') }
    } finally { window.clearTimeout(timeout); if (request.current === controller) request.current = null }
  }, [play, videoRef, audioRef])

  useEffect(() => {
    if (!music) { clear(); return }
    const source = assign(music)
    if (!source) return
    if (suspended || !wantsPlay.current || (videoRef.current && (!videoPlaying || videoRef.current.paused))) { pause(); return }
    if (!source.url && !source.refreshed) void refresh(source)
    else play(source, Boolean(videoRef.current))
  }, [music, suspended, videoPlaying, assign, clear, pause, play, refresh, videoRef])
  useEffect(() => {
    const audio = audioRef.current
    return () => {
      audio?.pause()
      audio?.removeAttribute('src')
      if (audio) audio.load()
      clear()
    }
  }, [clear, audioRef])

  useEffect(() => {
    if (status !== 'loading' || suspended) return
    const source = sourceRef.current
    const timer = window.setTimeout(() => {
      if (!source || sourceRef.current !== source) return
      denied.current = true
      request.current?.abort()
      pause()
      setStatus('error')
    }, 8000)
    return () => window.clearTimeout(timer)
  }, [status, suspended, pause])

  function select(selection: StoryMusicSelection | null) {
    wantsPlay.current = true
    denied.current = false
    if (!selection) { clear(); setStatus('paused'); return }
    const source = assign(selection)
    if (!source) return
    const video = videoRef.current
    if (video) {
      video.currentTime = 0
      void video.play().catch(() => pause())
    }
    setStatus('loading')
    if (source.url) play(source, true)
    else void refresh(source)
  }

  function toggle() {
    const source = sourceRef.current
    if (!source) return
    if (status === 'playing' || status === 'loading') {
      wantsPlay.current = false
      pause()
      setStatus('paused')
      return
    }
    wantsPlay.current = true
    denied.current = false
    const video = videoRef.current
    if (video) {
      if (video.ended || video.currentTime >= source.selection.duration) video.currentTime = 0
      void video.play().catch(() => pause())
    }
    setStatus('loading')
    if (status === 'error' && source.selection.provider === 'jamendo') {
      source.refreshed = false
      void refresh(source)
    } else play(source, true)
  }

  function synchronize() {
    const source = sourceRef.current
    if (!source || !audioRef.current) return
    if (offset() >= source.selection.duration) { pause(); return }
    if (!suspended && !videoRef.current?.paused) play(source, true)
    else audioRef.current.currentTime = source.selection.start + offset()
  }

  function onTimeUpdate() {
    const source = sourceRef.current
    const audio = audioRef.current
    if (!source || !audio) return
    if (audio.currentTime >= source.selection.start + source.selection.duration) {
      if (videoRef.current) pause()
      else audio.currentTime = source.selection.start
    }
  }

  return {
    status, select, toggle, synchronize,
    onLoadedMetadata: () => {
      const source = sourceRef.current
      if (source && audioRef.current) audioRef.current.currentTime = source.selection.start + Math.min(offset(), source.selection.duration)
    },
    onPlaying: () => {
      const source = sourceRef.current
      const video = videoRef.current
      if (!source || !wantsPlay.current || suspendedRef.current || (video && (video.paused || video.readyState < 3))) { pause(); return }
      if (video && storyAudioPosition(source.selection.start, source.selection.duration, offset()) === undefined) { pause(); return }
      if (video) play(source, true)
      setStatus('playing')
    },
    onWaiting: () => { if (!audioRef.current?.paused) setStatus('loading') },
    onPause: () => { if (audioRef.current?.paused) setStatus(current => current === 'blocked' || current === 'error' ? current : 'paused') },
    onError: () => { const source = sourceRef.current; if (source && !request.current && audioRef.current?.error) void refresh(source) },
    onTimeUpdate,
    onEnded: () => {
      const source = sourceRef.current
      if (!source || videoRef.current || suspended || !wantsPlay.current) { setStatus('paused'); return }
      play(source, true)
    },
  }
}
