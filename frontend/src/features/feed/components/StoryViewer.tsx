import { useUiTranslation, useUiLocale } from '@/shared/i18n/locale'
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type FormEvent, type Dispatch, type SetStateAction } from 'react'
import {
  BookmarkPlus, ChevronLeft, ChevronRight, Flag,
  MoreHorizontal, Pause, Play, Share2, Trash2, Music2,
  Volume2, VolumeX, X,
} from 'lucide-react'
import { userLabel } from '../../../shared/utils/userLabel'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { Story } from '../types'
import type { ApiRequest } from '@/shared/types/api'
import StoryPreview from './StoryPreview'
import StoryReactionBar from './StoryReactionBar'
import StoryReplyComposer, { type StoryReplyState } from './StoryReplyComposer'
import { preloadStoryAudio, readStoryMuted, writeStoryMuted } from '../lib/storyAudioCache'
import { useStoryAudioPlayback } from '../hooks/useStoryAudioPlayback'
import { recordStoryView } from '../api/stories'
import { relativeStoryTime } from '../utils/storyTime'
import StoryActivity from './StoryActivity'
import StoryHighlightEditor from './StoryHighlightEditor'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { useLatest } from '../../../shared/hooks/useLatest'
import { bindStoryVideoProgress } from '../lib/storyVideoProgress'

/** Scroll only overflowing track labels; duplicate the track for a seamless loop. */
function StoryMusicLabel({ title }: { title: string }) {
  const viewport = useRef<HTMLSpanElement>(null)
  const track = useRef<HTMLSpanElement>(null)
  useLayoutEffect(() => {
    const container = viewport.current, label = track.current
    if (!container || !label) return
    let animation: Animation | undefined
    const measure = () => {
      animation?.cancel()
      animation = undefined
      const overflow = label.offsetWidth > container.clientWidth
      const duplicate = label.nextElementSibling as HTMLSpanElement | null
      if (duplicate) duplicate.hidden = !overflow
      if (!overflow || window.matchMedia?.('(prefers-reduced-motion: reduce)').matches || !label.parentElement?.animate) return
      const distance = label.offsetWidth + 24
      animation = label.parentElement.animate([{ transform: 'translateX(0)' }, { transform: `translateX(-${distance}px)` }], { duration: Math.max(3000, distance / 28 * 1000), iterations: Infinity, easing: 'linear' })
    }
    measure()
    const observer = typeof ResizeObserver === 'undefined' ? undefined : new ResizeObserver(measure)
    observer?.observe(container)
    observer?.observe(label)
    const motion = window.matchMedia?.('(prefers-reduced-motion: reduce)')
    motion?.addEventListener?.('change', measure)
    return () => { observer?.disconnect(); motion?.removeEventListener?.('change', measure); animation?.cancel() }
  }, [title])
  return <span className="flex min-w-0 items-center gap-ui-1 text-ui-caption text-white/90" title={title}>
    <Music2 className="size-icon-sm shrink-0" aria-hidden="true"/>
    <span ref={viewport} className="min-w-0 flex-1 overflow-hidden">
      <span className="inline-flex w-max items-center gap-6 whitespace-nowrap">
        <span ref={track}>{title}</span><span aria-hidden="true" hidden>{title}</span>
      </span>
    </span>
  </span>
}

type Props = {
  activeStory: Story
  stories: Story[]
  setActiveStoryId: (id: number | null) => void
} & ({ mode: 'highlight'; title: string } | {
  mode?: 'feed'
  request?: ApiRequest
  name: string
  storyBusy: boolean
  deleteStory: (story: Story) => Promise<void>
  onReply: (story: Story, message: string) => Promise<boolean>
  replyDrafts?: Record<number, string>
  setReplyDrafts?: Dispatch<SetStateAction<Record<number, string>>>
  onProfile: (username: string) => void
  onShare: (story: Story) => void
  onReport: (story: Story) => void
  onOpenMessages: () => void
})

const STORY_DURATION = 7000

export default function StoryViewer(props: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const [now, setNow] = useState(Date.now)
  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 60_000)
    return () => window.clearInterval(timer)
  }, [])

  const { activeStory, stories, setActiveStoryId: commitStoryId } = props
  const commitRef = useLatest(commitStoryId)
  const [closing, setClosing] = useState(false)
  const closeTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const transitionTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const [transitioning, setTransitioning] = useState(false)
  const transitionTarget = useRef<number | null>(null)
  const transitionHandler = useRef<((id: number) => boolean) | null>(null)
  const setActiveStoryId = useCallback((id: number | null) => {
    if (closeTimer.current !== null || transitionTimer.current !== null) return
    if (id !== null) {
      if (!transitionHandler.current?.(id)) commitRef.current(id)
      return
    }
    if (window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches || !dialogRef.current?.animate) {
      commitRef.current(null)
      return
    }
    setClosing(true)
    closeTimer.current = setTimeout(() => commitRef.current(null), 200)
  }, [commitRef])
  useEffect(() => () => {
    if (closeTimer.current !== null) clearTimeout(closeTimer.current)
    if (transitionTimer.current !== null) clearTimeout(transitionTimer.current)
  }, [])
  const highlight = props.mode === 'highlight' ? props : null
  const feed = props.mode === 'highlight' ? null : props
  const request = feed?.request
  const authorLabel = userLabel(activeStory.authorDisplayName, activeStory.author)
  const [paused, setPaused] = useScopedState(activeStory.id, false)
  const [muted, setMuted] = useState(readStoryMuted)
  const [imageProgress, setImageProgress] = useScopedState(activeStory.id, 0)
  // Never persist plaintext before E2EE verification; the session overlay owns unsent drafts.
  const [localDrafts, setLocalDrafts] = useState<Record<number, string>>({})
  const replyDrafts = feed?.replyDrafts ?? localDrafts
  const setReplyDrafts = feed?.setReplyDrafts ?? setLocalDrafts
  const reply = replyDrafts[activeStory.id] ?? ''
  const [replySending, setReplySending] = useState(false)
  const [replyFocused, setReplyFocused] = useScopedState(activeStory.id, false)
  const [replyStates, setReplyStates] = useState<Record<number, StoryReplyState>>({})
  const replyState = replyStates[activeStory.id] ?? 'idle'
  const replyLock = useRef(false)
  const replyStoryId = useLatest(activeStory.id)
  const [highlightOpen, setHighlightOpen] = useScopedState(activeStory.id, false)
  const [highlightSaved, setHighlightSaved] = useScopedState(activeStory.id, false)
  const [menuOpen, setMenuOpen] = useScopedState(activeStory.id, false)
  const [activityOpen, setActivityOpen] = useScopedState(activeStory.id, false)
  const imageElapsedRef = useRef(0)
  const stageRef = useRef<HTMLElement>(null)
  const mediaRef = useRef<HTMLDivElement>(null)
  const carouselRef = useRef<HTMLDivElement>(null)
  const previousFrame = useRef<{ id: number; author: string; index: number } | null>(null)
  const wheelGesture = useRef({ accumulated: 0, lastEvent: 0, consumed: false })
  const touchStart = useRef<{ x: number; y: number } | null>(null)
  const videoRef = useRef<HTMLVideoElement>(null)
  const videoProgressRef = useRef<HTMLSpanElement>(null)
  const dialogRef = useRef<HTMLDivElement>(null)
  const replyInputRef = useRef<HTMLInputElement>(null)
  const optionsButtonRef = useRef<HTMLButtonElement>(null)

  const groups = useMemo(() => {
    const authors = new Map<string, Story[]>()
    for (const story of stories) {
      if (!authors.has(story.author)) authors.set(story.author, [])
      authors.get(story.author)!.push(story)
    }
    return Array.from(authors.values()).map((items) => props.mode === 'highlight' ? items
      : [...items].sort((a, b) => Date.parse(a.createdAt) - Date.parse(b.createdAt)),
    )
  }, [stories, props.mode])

  const sequence = useMemo(() => groups.flat(), [groups])
  const sequenceIndex = sequence.findIndex((story) => story.id === activeStory.id)
  const previousId = sequenceIndex > 0 ? sequence[sequenceIndex - 1].id : null
  const nextId = sequence[sequenceIndex + 1]?.id ?? null
  const authorStories = groups.find((items) => items[0]?.author === activeStory.author) ?? [activeStory]
  const previewGroups = highlight ? sequence.map(story => [story]) : groups
  const previewIndex = previewGroups.findIndex(items => items.some(story => story.id === activeStory.id))
  useLayoutEffect(() => {
    transitionHandler.current = (id) => {
      const stage = stageRef.current
      if (!stage?.animate || window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches) return false
      const nextIndex = sequence.findIndex(story => story.id === id)
      if (nextIndex < 0 || nextIndex === sequenceIndex) return false
      // Stories within one author group change only the media, not the viewer stage.
      if (sequence[nextIndex].author === sequence[sequenceIndex]?.author) return false
      const direction = nextIndex > sequenceIndex ? 1 : -1
      const distance = Math.min(stage.offsetWidth * .055, 24)
      transitionTarget.current = id
      setTransitioning(true)
      stage.animate([
        { transform: 'translateX(0)', opacity: 1 },
        { transform: `translateX(${-direction * distance}px)`, opacity: .18 },
      ], { duration: 120, easing: 'cubic-bezier(.4,0,1,1)', fill: 'forwards' })
      transitionTimer.current = setTimeout(() => {
        transitionTimer.current = null
        commitRef.current(id)
        setTransitioning(false)
      }, 120)
      return true
    }
    return () => { transitionHandler.current = null }
  }, [sequence, sequenceIndex, commitRef])

  useLayoutEffect(() => {
    const previous = previousFrame.current
    previousFrame.current = { id: activeStory.id, author: activeStory.author, index: previewIndex }
    const stage = stageRef.current
    if (transitionTarget.current === activeStory.id) {
      transitionTarget.current = null
      stage?.getAnimations?.().forEach(animation => animation.cancel())
      if (stage) stage.style.zIndex = ''
      const direction = previous && sequence.findIndex(story => story.id === previous.id) > sequenceIndex ? -1 : 1
      const distance = Math.min((stage?.offsetWidth ?? 0) * .055, 24)
      const incoming = stage?.animate?.([
        { transform: `translateX(${direction * distance}px)`, opacity: .18 },
        { transform: 'translateX(0)', opacity: 1 },
      ], { duration: 200, easing: 'cubic-bezier(.16,1,.3,1)' })
      return () => incoming?.cancel()
    }
    if (window.matchMedia?.('(prefers-reduced-motion: reduce)')?.matches) return
    if (!previous) {
      const animation = stage?.animate?.([{ opacity: 0, transform: 'scale(.95)' }, { opacity: 1, transform: 'scale(1)' }], { duration: 250, easing: 'cubic-bezier(.2,.8,.2,1)' })
      return () => animation?.cancel()
    }
    if (previous.id === activeStory.id) return
    const changedGroup = previous.index !== previewIndex || previous.author !== activeStory.author
    const direction = previewIndex >= previous.index ? 1 : -1
    const animation = changedGroup
      ? stage?.animate?.([{ transform: `translateX(${direction * 24}px)`, opacity: .8 }, { transform: 'translateX(0)', opacity: 1 }], { duration: 280, easing: 'cubic-bezier(.22,.8,.22,1)' })
      : mediaRef.current?.animate?.([{ opacity: .8 }, { opacity: 1 }], { duration: 180, easing: 'ease-out' })
    return () => animation?.cancel()
  }, [activeStory.id, activeStory.author, previewIndex, sequence, sequenceIndex])
  useEffect(() => {
    for (const story of [sequence[sequenceIndex - 1], sequence[sequenceIndex + 1]]) {
      if (story?.attachment?.url && story.attachment.kind !== 'video') {
        const image = new Image()
        image.src = story.attachment.url
      }
    }
  }, [sequence, sequenceIndex])
  const authorIndex = authorStories.findIndex((story) => story.id === activeStory.id)
  const isOwner = activeStory.author === feed?.name
  const attachment = activeStory.attachment
  const isVideo = attachment?.kind === 'video'
  const music = activeStory.music
  const [soundBlocked, setSoundBlocked] = useScopedState(activeStory.id, false)
  const [videoWaiting, setVideoWaiting] = useScopedState(activeStory.id, true)
  const duration = !isVideo && music && Number.isFinite(music.duration) && music.duration >= 5 && music.duration <= 15
    ? music.duration * 1000 : attachment ? STORY_DURATION : 15_000
  const playbackPaused = paused || menuOpen || replySending || replyFocused || Boolean(reply.trim()) || activityOpen || closing || transitioning || highlightOpen
  useLayoutEffect(() => { imageElapsedRef.current = 0 }, [activeStory.id])
  const audio = useStoryAudioPlayback(activeStory.id, music, playbackPaused || (isVideo && videoWaiting), muted, imageElapsedRef)
  const musicError = audio.failed
  const soundMuted = muted || soundBlocked || audio.blocked
  useEffect(() => {
    if (muted) return
    preloadStoryAudio(sequence[sequenceIndex + 1]?.music, 'intent')
    preloadStoryAudio(sequence[sequenceIndex - 1]?.music, 'nearby')
  }, [sequence, sequenceIndex, muted])

  function toggleSound() {
    const next = !muted && !soundBlocked && !audio.blocked && !musicError
    setMuted(next)
    setSoundBlocked(false)
    writeStoryMuted(next)
    if (music && !next) audio.retryFromGesture()
    const video = videoRef.current
    if (video) {
      video.muted = next
      if (!next && !playbackPaused) void video.play().catch(error => {
        if (error?.name === 'NotAllowedError') setSoundBlocked(true)
      })
    }
  }

  const latestRequest = useLatest(request)
  const countsAsView = Boolean(request && feed && !isOwner)
  useEffect(() => {
    const send = latestRequest.current
    if (!countsAsView || !send) return
    // Best effort: a view that cannot be recorded must not interrupt watching; reopening retries it.
    void recordStoryView(send, activeStory.id).catch(() => {})
  }, [activeStory.id, countsAsView, latestRequest])

  useEffect(() => {
    if (isVideo || playbackPaused) return
    let last = performance.now()
    const timer = window.setInterval(() => {
      const now = performance.now()
      const elapsed = Math.min(duration, imageElapsedRef.current + now - last)
      imageElapsedRef.current = elapsed
      last = now
      setImageProgress((elapsed / duration) * 100)
      if (elapsed >= duration) {
        window.clearInterval(timer)
        setActiveStoryId(nextId)
      }
    }, 50)
    return () => window.clearInterval(timer)
  }, [activeStory.id, duration, isVideo, playbackPaused, nextId, setActiveStoryId, setImageProgress])

  useEffect(() => {
    const video = videoRef.current
    const bar = videoProgressRef.current
    if (isVideo && video && bar) return bindStoryVideoProgress(video, bar, seconds => { imageElapsedRef.current = seconds * 1000 })
  }, [activeStory.id, isVideo, attachment?.url])

  useEffect(() => {
    if (!isVideo || !videoRef.current) return
    if (playbackPaused) videoRef.current.pause()
    else {
      const video = videoRef.current
      let current = true
      void video.play().catch(error => {
        if (!current || error?.name === 'AbortError') return
        if (error?.name === 'NotAllowedError') {
          setSoundBlocked(true)
          video.muted = true
          void video.play().catch(() => { if (current) setPaused(true) })
        } else setPaused(true)
      })
      return () => { current = false; video.pause() }
    }
  }, [activeStory.id, isVideo, playbackPaused, setPaused, setSoundBlocked])

  useEffect(() => {
    const previouslyFocused = document.activeElement as HTMLElement | null
    dialogRef.current?.focus()
    return () => previouslyFocused?.focus?.()
  }, [])

  useEffect(() => {
    function onKeyDown(event: KeyboardEvent) {
      if (activityOpen) {
        if (event.key === 'Escape') {
          event.preventDefault()
          setActivityOpen(false)
        }
        return
      }
      if (highlightOpen) {
        if (event.key === 'Escape') {
          event.preventDefault()
          setHighlightOpen(false)
          optionsButtonRef.current?.focus()
        }
        return
      }
      if (event.key === 'Escape') {
        event.preventDefault()
        if (document.activeElement === replyInputRef.current && replyInputRef.current) {
          replyInputRef.current.blur()
          dialogRef.current?.focus({ preventScroll: true })
          return
        }
        if (menuOpen) setMenuOpen(false)
        else setActiveStoryId(null)
        return
      }
      const typing = event.target instanceof HTMLElement &&
        (event.target.matches('input,textarea') || event.target.isContentEditable)
      if (typing || event.isComposing || (event.target instanceof Element && event.target.closest('[data-slot="story-reply-composer"]'))) return
      if (event.key === 'ArrowLeft' && previousId !== null) {
        event.preventDefault()
        setActiveStoryId(previousId)
      }
      if (event.key === 'ArrowRight') {
        event.preventDefault()
        setActiveStoryId(nextId)
      }
      if (event.code === 'Space') {
        event.preventDefault()
        setPaused((current) => !current)
      }
    }
    window.addEventListener('keydown', onKeyDown)
    return () => window.removeEventListener('keydown', onKeyDown)
  }, [activityOpen, setActivityOpen, highlightOpen, menuOpen, nextId, previousId, setActiveStoryId, setHighlightOpen, setMenuOpen, setPaused])

  useEffect(() => {
    const viewer = dialogRef.current
    if (!viewer) return
    const gesture = wheelGesture.current
    function onWheel(event: WheelEvent) {
      if (event.ctrlKey || event.metaKey || menuOpen || activityOpen || highlightOpen || closing) return
      const target = event.target
      if (target instanceof Element) {
        if (target.closest('input, textarea, select, [contenteditable="true"], [role="menu"], [data-slot="story-reply-composer"]')) return
        for (let node: Element | null = target; node && node !== viewer; node = node.parentElement) {
          if (node instanceof HTMLElement && node.scrollHeight > node.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(node).overflowY)) return
        }
      }
      event.preventDefault()
      const now = performance.now()
      if (now - gesture.lastEvent > 160) { gesture.accumulated = 0; gesture.consumed = false }
      gesture.lastEvent = now
      if (gesture.consumed || transitionTimer.current !== null || closeTimer.current !== null) return
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? viewer!.clientHeight : 1
      const delta = (Math.abs(event.deltaX) > Math.abs(event.deltaY) ? event.deltaX : event.deltaY) * unit
      if (gesture.accumulated && Math.sign(delta) !== Math.sign(gesture.accumulated)) gesture.accumulated = 0
      gesture.accumulated += delta
      if (Math.abs(gesture.accumulated) < 45) return
      gesture.consumed = true
      const id = gesture.accumulated > 0 ? nextId : previousId
      if (id !== null) setActiveStoryId(id)
    }
    viewer.addEventListener('wheel', onWheel, { passive: false })
    return () => viewer.removeEventListener('wheel', onWheel)
  }, [menuOpen, activityOpen, highlightOpen, closing, previousId, nextId, setActiveStoryId])

  async function submitReply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const text = reply.trim()
    if (!feed || isOwner || replyLock.current || !text) return
    const storyId = activeStory.id
    const submitted = reply
    replyLock.current = true
    setReplySending(true)
    setReplyStates(current => ({ ...current, [storyId]: 'preparing' }))
    try {
      if (await feed.onReply(activeStory, text)) {
        setReplyDrafts(current => {
          if (current[storyId] !== submitted) return current
          const next = { ...current }
          delete next[storyId]
          return next
        })
        setReplyStates(current => ({ ...current, [storyId]: 'queued' }))
        if (replyStoryId.current === storyId) replyInputRef.current?.blur()
      } else setReplyStates(current => ({ ...current, [storyId]: 'failed' }))
    } catch { setReplyStates(current => ({ ...current, [storyId]: 'failed' })) }
    finally {
      replyLock.current = false
      setReplySending(false)
    }
  }

  const closeHighlight = () => {
    setHighlightOpen(false)
    optionsButtonRef.current?.focus()
  }
  const iconButton = 'grid size-control-touch flex-none cursor-pointer place-items-center rounded-full border-0 bg-transparent p-0 text-white hover:bg-white/15 aria-expanded:bg-white/20 disabled:cursor-not-allowed disabled:opacity-50'
  const menuItem = 'flex min-h-control-touch w-full cursor-pointer items-center gap-ui-2 rounded-ui-sm border-0 bg-transparent px-ui-3 text-left text-ui-body font-semibold text-white hover:bg-white/10 disabled:cursor-not-allowed disabled:opacity-50'

  return (
    <div
      data-slot="story-viewer"
      data-story-id={activeStory.id}
      className={'fixed inset-0 z-350 overflow-hidden bg-story-viewer-backdrop text-white transition-opacity duration-200 motion-reduce:transition-none ' + (closing ? 'opacity-0 pointer-events-none' : 'opacity-100')}
      role="dialog"
      aria-modal="true"
      aria-label={'Khoảnh khắc của ' + authorLabel}
      ref={dialogRef}
      tabIndex={-1}
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) setActiveStoryId(null)
      }}
    >
      <div className="pointer-events-none absolute inset-x-0 top-0 z-10 hidden items-center justify-between px-5 py-3 lg:flex">
        <span className="text-xl font-bold tracking-tight text-white">socco.</span>
        <button type="button" aria-label={trUi("common.close")} className={iconButton + ' pointer-events-auto'} onClick={() => setActiveStoryId(null)}><X size={28} aria-hidden="true" /></button>
      </div>
      <div className="relative mx-auto flex h-dvh w-full items-center justify-center lg:p-3"
        onMouseDown={event => { if (event.target === event.currentTarget) setActiveStoryId(null) }}>
        <div ref={carouselRef} className="relative h-dvh w-full lg:h-full lg:w-auto lg:aspect-9/16 lg:max-w-[calc(100vw-112px)]">
          {[-2, -1, 1, 2].map(offset => {
            const items = previewGroups[previewIndex + offset]
            if (!items?.length) return null
            const story = items[0]
            const label = highlight ? (story as Story & { title?: string }).title ?? authorLabel : userLabel(story.authorDisplayName, story.author)
            return <button key={story.id} data-preview-offset={offset} type="button" aria-label={'Xem ' + label} onClick={() => setActiveStoryId(story.id)}
              className={'absolute top-1/2 hidden aspect-9/16 w-[40%] -translate-y-1/2 cursor-pointer overflow-hidden rounded-lg border-0 bg-story-canvas p-0 text-white will-change-transform ' + (offset === -1 ? 'right-[calc(100%+56px)] lg:block' : offset === 1 ? 'left-[calc(100%+56px)] lg:block' : offset === -2 ? 'right-[calc(140%+72px)] 2xl:block' : 'left-[calc(140%+72px)] 2xl:block')}>
              <StoryPreview story={story} />
              <span data-preview-overlay className="absolute inset-0 bg-black/45" />
              <span data-preview-overlay className="absolute inset-0 flex flex-col items-center justify-center gap-2 px-2">
                <UserAvatar username={story.author} name={label} className="size-12 border-2 border-white text-ui-body" />
                <strong className="max-w-full truncate text-sm">{label}</strong>
                {!highlight && <small className="text-xs text-white/80">{relativeStoryTime(story.createdAt, trUi('feed.justPosted'), now, locale)}</small>}
              </span>
            </button>
          })}
          {previousId !== null && <button type="button" aria-label={trUi("common.ui.previousStory")} onClick={() => setActiveStoryId(previousId)} className="absolute top-1/2 right-[calc(100%+12px)] z-10 hidden size-8 -translate-y-1/2 place-items-center rounded-full border-0 bg-white/20 p-0 text-white hover:bg-white/35 lg:grid"><ChevronLeft size={20} /></button>}
          {nextId !== null && <button type="button" aria-label={trUi("common.ui.nextStory")} onClick={() => setActiveStoryId(nextId)} className="absolute top-1/2 left-[calc(100%+12px)] z-10 hidden size-8 -translate-y-1/2 place-items-center rounded-full border-0 bg-white/20 p-0 text-white hover:bg-white/35 lg:grid"><ChevronRight size={20} /></button>}
        <section ref={stageRef} className="relative isolate h-full w-full overflow-hidden bg-black will-change-transform lg:rounded-lg"
          onTouchStart={event => { const touch = event.touches[0]; touchStart.current = touch ? { x: touch.clientX, y: touch.clientY } : null }}
          onTouchEnd={event => { const start = touchStart.current; touchStart.current = null; const touch = event.changedTouches[0]; if (!start || !touch || menuOpen || activityOpen || highlightOpen) return; const dx = touch.clientX - start.x; const dy = touch.clientY - start.y; if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5) { if (dx < 0) setActiveStoryId(nextId); else if (previousId !== null) setActiveStoryId(previousId) } }}
          onTouchCancel={() => { touchStart.current = null }}
          aria-label={'Đang xem Story của ' + authorLabel}>
          <div ref={mediaRef} data-slot="story-media" className="absolute inset-0 z-0 grid place-items-center">
            {!attachment ? (
              <div className="story-screen-text box-border grid size-full place-items-center px-[clamp(3rem,12%,5rem)] py-[clamp(3.75rem,16dvh,7rem)] text-center text-[length:clamp(1.15rem,3vw,1.9rem)] leading-[1.35] font-bold text-white story-narrow:px-[3.1rem] story-narrow:py-[clamp(3.75rem,13dvh,5.5rem)]"
                data-story-background={activeStory.background ?? 'berry'}>
                <p className="m-0 max-h-full min-h-0 w-full overflow-auto wrap-anywhere whitespace-pre-wrap" tabIndex={0} onFocus={() => setPaused(true)} onBlur={() => setPaused(false)}>{activeStory.text}</p>
              </div>
            ) : isVideo ? (
              <video key={activeStory.id} ref={videoRef} src={attachment.url} className="size-full object-contain"
                muted={muted || soundBlocked} playsInline
                onPlaying={() => setVideoWaiting(false)}
                onWaiting={() => setVideoWaiting(true)}
                onPause={() => setVideoWaiting(true)}
                onSeeking={() => setVideoWaiting(true)}
                onSeeked={event => { imageElapsedRef.current = event.currentTarget.currentTime * 1000; setVideoWaiting(event.currentTarget.paused || event.currentTarget.readyState < 3) }}
                onEnded={() => setActiveStoryId(nextId)}
                aria-label={attachment.name}
              />
            ) : (
              <img key={activeStory.id} src={attachment.url} alt={attachment.name} className="size-full object-contain" />
            )}
          </div>
          <span aria-hidden="true" className="pointer-events-none absolute inset-x-0 top-0 z-1 h-32 bg-linear-to-b from-black/55 to-transparent" />
          <span aria-hidden="true" className="pointer-events-none absolute inset-x-0 bottom-0 z-1 h-40 bg-linear-to-t from-black/60 to-transparent" />

          {previousId !== null && (
            <button type="button" aria-label={trUi("common.ui.previousStory")} onClick={() => setActiveStoryId(previousId)}
              className="group absolute inset-y-24 left-0 lg:hidden z-2 flex w-1/3 cursor-pointer items-center justify-start border-0 bg-transparent pl-ui-3 text-white">
              <ChevronLeft size={32} aria-hidden="true" className="hidden rounded-full bg-black/40 p-ui-1 opacity-0 transition-opacity group-hover:opacity-100 group-focus-visible:opacity-100 lg:block" />
            </button>
          )}
          {nextId !== null && (
            <button type="button" aria-label={trUi("common.ui.nextStory")} onClick={() => setActiveStoryId(nextId)}
              className="group absolute inset-y-24 right-0 lg:hidden z-2 flex w-1/3 cursor-pointer items-center justify-end border-0 bg-transparent pr-ui-3 text-white">
              <ChevronRight size={32} aria-hidden="true" className="hidden rounded-full bg-black/40 p-ui-1 opacity-0 transition-opacity group-hover:opacity-100 group-focus-visible:opacity-100 lg:block" />
            </button>
          )}

          <div className="absolute inset-x-0 top-0 z-3 px-ui-2 pt-ui-3">
            <div className="flex gap-1 px-ui-1" role="progressbar" aria-valuemin={0} aria-valuemax={authorStories.length} aria-valuenow={authorIndex + 1}
              aria-label={'Tin ' + (authorIndex + 1) + ' trên ' + authorStories.length}>
              {authorStories.map((story, index) => (
                <span key={story.id} className="h-0.75 flex-1 overflow-hidden rounded-full bg-white/40">
                  {isVideo && index === authorIndex ? (
                    <span key="video" ref={videoProgressRef} className="block h-full w-full origin-left bg-white [transform:scaleX(0)] data-[indeterminate=true]:motion-safe:animate-pulse data-[indeterminate=true]:bg-white/35" />
                  ) : (
                    <span key="static" className="block h-full bg-white"
                      style={{ width: index < authorIndex ? '100%' : index === authorIndex ? imageProgress + '%' : '0%' }} />
                  )}
                </span>
              ))}
            </div>
            <div className="mt-ui-2 flex items-center gap-ui-2 px-ui-1">
              {feed ? (
                <button type="button" className="flex min-w-0 flex-1 cursor-pointer items-center gap-ui-2 border-0 bg-transparent p-0 text-left text-white"
                  onClick={() => feed.onProfile(activeStory.author)} title={'Xem hồ sơ ' + authorLabel}>
                  <UserAvatar storyStatus="none" username={activeStory.author} name={authorLabel} className="size-8 flex-none border-2 border-white text-ui-label font-black" />
                  <span className="min-w-0 flex-1">
                    <span className={music ? 'flex min-w-0 items-baseline gap-ui-2' : 'block'}>
                      <strong className="block min-w-0 truncate text-ui-subtitle [text-shadow:0_1px_3px_rgba(0,0,0,.5)]">{authorLabel}</strong>
                      <time dateTime={activeStory.createdAt} className="block shrink-0 text-ui-caption text-white/85">{relativeStoryTime(activeStory.createdAt, trUi('feed.justPosted'), now, locale)}</time>
                    </span>
                    {music && <StoryMusicLabel key={activeStory.id} title={music.title + (music.artist ? ' · ' + music.artist : '') + (musicError ? ' · Không phát được nhạc' : '')}/>}
                  </span>
                </button>
              ) : (
                <span className="flex min-w-0 flex-1 items-center gap-ui-2">
                  <UserAvatar storyStatus="none" username={activeStory.author} name={authorLabel} className="size-10.5 flex-none border-2 border-white text-ui-label font-black" />
                  <span className="min-w-0 flex-1">
                    <span className={music ? 'flex min-w-0 items-baseline gap-ui-2' : 'block'}>
                      <strong className="block min-w-0 truncate text-ui-subtitle [text-shadow:0_1px_3px_rgba(0,0,0,.5)]">{authorLabel}</strong>
                      <time dateTime={activeStory.createdAt} className="block shrink-0 text-ui-caption text-white/85">{relativeStoryTime(activeStory.createdAt, trUi('feed.justPosted'), now, locale)}</time>
                    </span>
                    {music && <StoryMusicLabel key={activeStory.id} title={music.title + (music.artist ? ' · ' + music.artist : '') + (musicError ? ' · Không phát được nhạc' : '')}/>}
                  </span>
                </span>
              )}
              <button type="button" className={iconButton} title={paused ? trUi("common.next") : trUi("common.ui.pause")}
                aria-label={paused ? trUi("common.ui.resumeStory") : trUi("common.ui.pauseStory")} onClick={() => setPaused((v) => !v)}>
                {paused ? <Play size={20} aria-hidden="true" /> : <Pause size={20} aria-hidden="true" />}
              </button>
              {(isVideo || music) && (
                <button type="button" className={iconButton} aria-label={musicError ? trUi("common.retry") : soundMuted ? trUi("common.ui.soundOn") : trUi("common.ui.soundOff")} onClick={toggleSound}>
                  {soundMuted || musicError ? <VolumeX size={20} aria-hidden="true" /> : <Volume2 size={20} aria-hidden="true" />}
                </button>
              )}
              {feed && (
                <div className="relative">
                  <button ref={optionsButtonRef} type="button" className={iconButton} aria-label={trUi("common.ui.storyOptions")} aria-expanded={menuOpen}
                    onClick={() => setMenuOpen((v) => !v)}>
                    <MoreHorizontal size={22} aria-hidden="true" />
                  </button>
                  {menuOpen && (
                    <div className="absolute top-full right-0 z-5 mt-ui-1 grid w-56 gap-ui-1 rounded-ui-md bg-story-surface p-ui-1 shadow-ui-overlay motion-safe:animate-in motion-safe:fade-in motion-safe:zoom-in-95 motion-safe:duration-150">
                      {isOwner ? (
                        <button type="button" className={menuItem} disabled={feed.storyBusy} onClick={() => {
                          setMenuOpen(false)
                          void feed.deleteStory(activeStory)
                        }}><Trash2 size={18} aria-hidden="true" /> Xóa Story</button>
                      ) : (
                        <button type="button" className={menuItem} onClick={() => {
                          setMenuOpen(false)
                          feed.onReport(activeStory)
                        }}><Flag size={18} aria-hidden="true" /> Báo cáo Story</button>
                      )}
                      {request && isOwner && (
                        <button type="button" className={menuItem} onClick={() => {
                          setMenuOpen(false)
                          setPaused(true)
                          setHighlightOpen(true)
                        }}><BookmarkPlus size={18} aria-hidden="true" />{trUi("feed.addHighlight")}</button>
                      )}
                      <button type="button" className={menuItem} onClick={() => {
                        setMenuOpen(false)
                        feed.onShare(activeStory)
                      }}><Share2 size={18} aria-hidden="true" />{trUi("common.share")}</button>
                    </div>
                  )}
                </div>
              )}
              <button type="button" className={iconButton + " lg:hidden"} onClick={() => setActiveStoryId(null)}>
                <X size={24} aria-hidden="true" /><span className="sr-only">{trUi("common.close")}</span>
              </button>
            </div>
          </div>

          {request && feed && isOwner ? (
            <StoryActivity key={activeStory.id} request={request} storyId={activeStory.id}
              open={activityOpen} onOpenChange={setActivityOpen} onOpenMessages={feed.onOpenMessages} />
          ) : (
            <div className="absolute inset-x-0 bottom-0 z-3 px-ui-3 pb-[max(var(--soco-space-4,16px),env(safe-area-inset-bottom))]">
              {request && feed && <StoryReactionBar key={activeStory.id} request={request} storyId={activeStory.id} />}
              <div className="mt-ui-2 flex items-center gap-ui-2">
                {feed && !isOwner ? (
                  <StoryReplyComposer author={authorLabel} value={reply} state={replyState} busy={replySending}
                    inputRef={replyInputRef} onSubmit={submitReply} onFocusChange={setReplyFocused}
                    onChange={value => {
                      setReplyDrafts(current => ({ ...current, [activeStory.id]: value }))
                      setReplyStates(current => current[activeStory.id] === 'preparing' ? current : ({ ...current, [activeStory.id]: 'idle' }))
                    }} />
                ) : <span className="flex-1" />}
              </div>
            </div>
          )}

          {highlightSaved && <p role="status" className="absolute bottom-24 left-ui-3 z-5 m-0 rounded-ui-md bg-card px-ui-3 py-ui-2 text-ui-label text-foreground">Đã thêm vào Tin nổi bật.</p>}
          {request && isOwner && highlightOpen && (
            <div role="dialog" aria-modal="true" aria-labelledby="story-highlight-title" aria-describedby="story-highlight-desc"
              className="absolute inset-0 z-6 grid place-items-end bg-black/55"
              onMouseDown={(event) => { if (event.target === event.currentTarget) closeHighlight() }}>
              <div className="grid w-full gap-ui-3 rounded-t-ui-xl bg-card p-ui-4 pb-[max(var(--soco-space-4,16px),env(safe-area-inset-bottom))] text-foreground">
                <h2 id="story-highlight-title" className="m-0 text-ui-section font-bold">{trUi("feed.addHighlight")}</h2>
                <p id="story-highlight-desc" className="m-0 text-ui-body text-muted-foreground">Giữ Story này trên hồ sơ sau khi hết 24 giờ.</p>
                <StoryHighlightEditor key={activeStory.id} request={request} storyId={activeStory.id} onSaved={() => {
                  setHighlightOpen(false)
                  setHighlightSaved(true)
                }} />
                <button type="button" onClick={closeHighlight}
                  className="min-h-control-touch cursor-pointer rounded-ui-md border-0 bg-muted px-ui-3 text-ui-body font-semibold text-foreground">{trUi("common.cancel")}</button>
              </div>
            </div>
          )}
        </section>

        </div>
      </div>
    </div>
  )
}
