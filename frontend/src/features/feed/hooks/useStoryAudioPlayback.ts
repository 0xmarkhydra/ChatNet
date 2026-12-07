import { useCallback, useEffect, useRef, type RefObject } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { invalidateStoryAudio, takeStoryAudio, preferredStoryAudioFormat } from '../lib/storyAudioCache'
import type { StoryMusic } from '../types'
import { storyAudioPosition } from '../lib/storyTimeline'

type Status = 'loading' | 'ready' | 'playing' | 'waiting' | 'blocked' | 'error' | 'ended'
type Playback = { audio: HTMLAudioElement; status: Status; ready: boolean; operation: number; pending: boolean; synchronized: boolean }
const WAIT_LIMIT = 8000
const readOffset = (elapsed: RefObject<number>) => Math.max(0, elapsed.current / 1000)

export function useStoryAudioPlayback(
  storyId: number, music: StoryMusic | undefined, paused: boolean, muted: boolean,
  elapsed: RefObject<number>,
) {
  const [status, setStatus] = useScopedState<Status>(storyId, 'loading')
  const [attempt, setAttempt] = useScopedState(storyId, 0)
  const active = useRef<Playback | null>(null)
  const trackId = music?.trackId
  const start = music?.start ?? 0
  const duration = music?.duration ?? 0
  const playable = Boolean(trackId && music?.provider === 'jamendo' && Number.isFinite(start) && start >= 0 && Number.isFinite(duration) && duration > 0)
  const format = attempt % 2 === 0 ? preferredStoryAudioFormat() : 'mp32'
  const desired = useRef({ paused, muted })
  useEffect(() => { desired.current = { paused, muted } }, [paused, muted])

  const update = useCallback((entry: Playback, next: Status) => {
    if (active.current !== entry) return
    entry.status = next
    setStatus(next)
  }, [setStatus])

  const synchronize = useCallback((entry: Playback) => {
    const target = storyAudioPosition(start, duration, readOffset(elapsed))
    if (target === undefined) {
      update(entry, 'ended')
      entry.audio.pause()
      return false
    }
    if (Math.abs(entry.audio.currentTime - target) > .35) entry.audio.currentTime = target
    return true
  }, [start, duration, elapsed, update])

  const play = useCallback((entry: Playback, gesture = false) => {
    if (!entry.ready || entry.status === 'error' || entry.status === 'ended') return
    if (!gesture && (entry.pending || entry.status === 'blocked' || !entry.audio.paused)) return
    const { audio } = entry
    if (!synchronize(entry)) return
    const token = ++entry.operation
    entry.pending = true
    entry.synchronized = false
    void audio.play().then(() => {
      if (active.current !== entry || token !== entry.operation) return
      entry.pending = false
      if (!audio.paused && audio.readyState >= 3 && entry.status !== 'ended') update(entry, 'playing')
    }).catch(error => {
      if (active.current !== entry || token !== entry.operation) return
      entry.pending = false
      if (error?.name === 'AbortError') return
      if (import.meta.env.DEV) console.warn('[story-audio] play rejected', trackId, error?.name)
      update(entry, error?.name === 'NotAllowedError' ? 'blocked' : 'error')
      audio.pause()
    })
  }, [trackId, synchronize, update])

  useEffect(() => {
    if (!playable || !trackId) return
    const prepared = takeStoryAudio({ provider: 'jamendo', trackId, start, duration, title: '', artist: '' }, format)
    const audio = prepared.audio
    const entry: Playback = { audio, status: 'loading', ready: false, operation: 0, pending: false, synchronized: false }
    active.current = entry
    const usable = () => active.current === entry && entry.status !== 'error' && entry.status !== 'blocked' && entry.status !== 'ended'
    const ready = () => {
      if (usable() && audio.paused && !entry.pending) update(entry, 'ready')
    }
    const playing = () => {
      if (!usable() || audio.paused) return
      if (desired.current.paused || desired.current.muted) { audio.pause(); return }
      if (!entry.synchronized) {
        entry.synchronized = true
        if (!synchronize(entry)) return
      }
      update(entry, 'playing')
    }
    const waiting = () => { if (usable() && !audio.paused) { entry.synchronized = false; update(entry, 'waiting') } }
    const pause = () => { if (usable() && audio.paused) update(entry, 'ready') }
    const error = (cause?: unknown) => {
      if (active.current !== entry || entry.status === 'error' || entry.status === 'ended') return
      if (import.meta.env.DEV) console.warn('[story-audio] source failed', trackId, format, audio.error?.code ?? (cause instanceof Error ? cause.message : 'unknown'))
      ++entry.operation
      entry.pending = false
      update(entry, 'error')
      audio.pause()
    }
    const ended = () => {
      if (!usable()) return
      update(entry, 'ended')
      audio.pause()
    }
    const time = () => { if (audio.currentTime >= start + duration || elapsed.current >= duration * 1000) ended() }
    const listeners = { canplay: ready, playing, waiting, pause, error, ended, timeupdate: time }
    for (const [event, handler] of Object.entries(listeners)) audio.addEventListener(event, handler)
    void prepared.ready.then(() => {
      if (!usable()) return
      if (audio.error) { error(); return }
      entry.ready = true
      if (desired.current.paused || desired.current.muted) {
        audio.pause()
        ready()
      } else if (audio.paused) play(entry)
      else if (audio.readyState >= 3) playing()
    }).catch(error)
    return () => {
      active.current = null
      ++entry.operation
      for (const [event, handler] of Object.entries(listeners)) audio.removeEventListener(event, handler)
      prepared.dispose()
    }
  }, [playable, trackId, storyId, start, duration, attempt, format, play, synchronize, elapsed, update])

  useEffect(() => {
    const entry = active.current
    if (!entry) return
    if (paused || muted) {
      ++entry.operation
      entry.pending = false
      entry.audio.pause()
    } else play(entry)
  }, [storyId, paused, muted, play])

  // A broken stream may have expired. Refresh once, never retry autoplay denial.
  useEffect(() => {
    if (status !== 'error' || !trackId || muted || paused || attempt !== 0) return
    if (elapsed.current + 1000 >= duration * 1000) return
    const timer = setTimeout(() => {
      invalidateStoryAudio(trackId)
      setStatus('loading')
      setAttempt(value => value + 1)
    }, 200)
    return () => clearTimeout(timer)
  }, [status, trackId, muted, paused, attempt, duration, elapsed, setStatus, setAttempt])

  const waiting = playable && !muted && !paused && (status === 'loading' || status === 'ready' || status === 'waiting')
  useEffect(() => {
    if (!waiting) return
    const entry = active.current
    const timer = setTimeout(() => {
      if (!entry || active.current !== entry) return
      ++entry.operation
      entry.pending = false
      if (import.meta.env.DEV) console.warn('[story-audio] buffer timeout', trackId)
      update(entry, 'error')
      entry.audio.pause()
    }, WAIT_LIMIT)
    return () => clearTimeout(timer)
  }, [waiting, update, trackId, attempt])

  function retryFromGesture() {
    const entry = active.current
    if (!entry || paused || elapsed.current >= duration * 1000) return
    if (entry.status === 'error') {
      if (trackId) invalidateStoryAudio(trackId)
      setStatus('loading')
      setAttempt(value => value + 1)
    } else if (entry.ready && entry.status !== 'ended') {
      update(entry, 'ready')
      play(entry, true)
    }
  }

  const getElapsed = useCallback(() => {
    const entry = active.current
    if (!entry || desired.current.muted || desired.current.paused) return undefined
    if (entry.status === 'ended') return duration * 1000
    if (entry.status !== 'playing') return undefined
    return Math.min(duration, Math.max(0, entry.audio.currentTime - start)) * 1000
  }, [start, duration])

  return { waiting, blocked: playable && status === 'blocked', failed: playable && status === 'error', retryFromGesture, getElapsed }
}
