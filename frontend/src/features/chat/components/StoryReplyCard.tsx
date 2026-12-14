import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { CornerUpLeft, ImageOff, Play, LoaderCircle } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { readStoryReferences, type Story } from '../../feed'
import type { ApiRequest } from '../../../shared/types/api'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { userLabel } from '../../../shared/utils/userLabel'

type PreviewState = { status: 'loading' | 'ready' | 'unavailable'; stories: readonly Story[] }
const loading: PreviewState = { status: 'loading', stories: [] }
const unavailable: PreviewState = { status: 'unavailable', stories: [] }
const validId = (id: unknown): id is number => typeof id === 'number' && Number.isSafeInteger(id) && id > 0

function activeStories(value: unknown): Story[] {
  if (!Array.isArray(value)) return []
  return value.filter((item): item is Story => Boolean(item && validId(item.id) &&
    typeof item.author === 'string' && item.author.length &&
    typeof item.expiresAt === 'string' && Date.parse(item.expiresAt) > Date.now() &&
    typeof item.createdAt === 'string' &&
    (typeof item.text === 'string' || ['image', 'video'].includes(item.attachment?.kind))))
}

export function findStoryReplyPreview(stories: readonly Story[], id: number, author: string | undefined): Story | undefined {
  if (!validId(id) || !author) return undefined
  return stories.find(story => story.id === id && story.author.toLowerCase() === author.toLowerCase() &&
    Date.parse(story.expiresAt) > Date.now())
}

function safeImageUrl(value: unknown): string | undefined {
  if (typeof value !== 'string' || !value) return
  try {
    const url = new URL(value, window.location.origin)
    if (url.username || url.password) return
    if (url.protocol === 'https:' || (url.protocol === 'http:' && url.origin === window.location.origin)) return url.href
  } catch { /* A failed or malformed preview never blocks the message. */ }
}

const PreviewContext = createContext<{
  result: PreviewState
  canOpen: boolean
  open: (id: number, author: string | undefined) => Promise<void>
}>({ result: unavailable, canOpen: false, open: async () => {} })

/** One authorization-scoped set of exact Story references per timeline, not one request per bubble.
 * No signed media URLs or Story content are written to the outbox or local storage.
 */
export function StoryReplyPreviewProvider({ ids, request, onOpen, children }: {
  ids: readonly number[]
  request: ApiRequest
  onOpen?: (story: Story) => void
  children: ReactNode
}) {
  const requestRef = useLatest(request)
  const openRef = useLatest(onOpen)
  const idsKey = [...new Set(ids.filter(validId))].sort((a, b) => a - b).join(',')
  const enabled = Boolean(idsKey)
  const [result, setResult] = useScopedState<PreviewState>(idsKey || null, loading)
  const active = useRef(false)
  const current = useRef<{ controller: AbortController; promise: Promise<Story[] | null> } | null>(null)
  const opening = useRef<object | null>(null)

  const load = useCallback((invalidate = false): Promise<Story[] | null> => {
    if (!active.current) return Promise.resolve(null)
    if (invalidate) {
      current.current?.controller.abort()
      current.current = null
      setResult(loading)
    }
    if (current.current) return current.current.promise
    if (!navigator.onLine || document.visibilityState === 'hidden') {
      setResult(unavailable)
      return Promise.resolve(null)
    }
    const controller = new AbortController()
    const promise = Promise.resolve().then(async () => {
      if (controller.signal.aborted) return null
      const stories = activeStories(await readStoryReferences(requestRef.current, idsKey.split(',').map(Number), controller.signal))
      if (controller.signal.aborted || !active.current) return null
      setResult({ status: 'ready', stories })
      return stories
    }).catch(() => {
      if (!controller.signal.aborted && active.current) setResult(unavailable)
      return null
    }).finally(() => {
      if (current.current?.controller === controller) current.current = null
    })
    current.current = { controller, promise }
    return promise
  }, [requestRef, setResult, idsKey])

  useEffect(() => {
    if (!enabled) return
    active.current = true
    const refresh = () => { opening.current = null; void load(true) }
    refresh()
    window.addEventListener('chatnet:privacy-updated', refresh)
    window.addEventListener('online', refresh)
    window.addEventListener('offline', refresh)
    document.addEventListener('visibilitychange', refresh)
    const timer = window.setInterval(() => { if (!opening.current && document.visibilityState !== 'hidden') void load() }, 60_000)
    return () => {
      active.current = false
      opening.current = null
      current.current?.controller.abort()
      current.current = null
      window.clearInterval(timer)
      window.removeEventListener('chatnet:privacy-updated', refresh)
      window.removeEventListener('online', refresh)
      window.removeEventListener('offline', refresh)
      document.removeEventListener('visibilitychange', refresh)
    }
  }, [enabled, load])

  useEffect(() => {
    if (!enabled || !result.stories.length) return
    const nextExpiry = Math.min(...result.stories.map(story => Date.parse(story.expiresAt)))
    const timer = window.setTimeout(() => {
      setResult(previous => ({ ...previous, stories: activeStories(previous.stories) }))
    }, Math.min(2_147_483_647, Math.max(0, nextExpiry - Date.now())))
    return () => window.clearTimeout(timer)
  }, [enabled, result.stories, setResult])

  const open = useCallback(async (id: number, author: string | undefined) => {
    if (!active.current || !openRef.current || opening.current) return
    const attempt = {}
    opening.current = attempt
    try {
      // Re-check visibility at click time, not just when the message was loaded.
      const fresh = await load(true)
      if (!fresh || !active.current || opening.current !== attempt) return
      const story = findStoryReplyPreview(fresh, id, author)
      if (story) openRef.current?.(story)
    } finally {
      if (opening.current === attempt) opening.current = null
    }
  }, [load, openRef])

  // A new timeline render must not invalidate every preview consumer when its authorization state is unchanged.
  const previewResult = enabled ? result : unavailable
  const canOpen = enabled && Boolean(onOpen)
  const value = useMemo(() => ({ result: previewResult, canOpen, open }), [previewResult, canOpen, open])
  return <PreviewContext.Provider value={value}>{children}</PreviewContext.Provider>
}

export default function StoryReplyCard({ storyId, mine, author }: {
  storyId: number
  mine: boolean
  author?: string
}) {
  const trUi = useUiTranslation()
  const { result, canOpen, open } = useContext(PreviewContext)
  const story = findStoryReplyPreview(result.stories, storyId, author)
  const url = story?.attachment?.kind === 'image' ? safeImageUrl(story.attachment.url) : undefined
  const [failedImage, setFailedImage] = useState<string | undefined>()
  const image = url && failedImage !== url ? url : undefined
  if (!validId(storyId)) return null
  const title = story ? userLabel(story.authorDisplayName, story.author) : trUi('chat.storyReplyTitle')
  const caption = mine
    ? story ? trUi('chat.storyReplyOutgoingNamed', { name: title }) : trUi('chat.storyReplyOutgoing')
    : trUi('chat.storyReplyIncoming')
  const busy = result.status === 'loading'
  return (
    <div data-slot="story-reply-card" data-story-id={storyId} data-preview-state={story ? 'ready' : busy ? 'loading' : 'unavailable'}
      className={'flex max-w-full flex-col gap-ui-1 pb-ui-1 ' + (mine ? 'items-end self-end' : 'items-start self-start')}
      onContextMenu={event => event.stopPropagation()}>
      <span className="flex max-w-full items-center gap-1 text-ui-caption text-muted-foreground">
        <CornerUpLeft size={13} className="shrink-0" aria-hidden="true" />
        <span className="min-w-0 break-words">{caption}</span>
      </span>
      <div className={'flex max-w-full items-stretch gap-ui-1 ' + (mine ? 'flex-row-reverse' : 'flex-row')}>
        <span aria-hidden="true" data-slot="story-reply-line" className="w-0.5 shrink-0 rounded-full bg-border" />
        <button type="button" data-slot="story-reply-thumbnail"
          disabled={!story || !canOpen} aria-label={story && canOpen ? trUi('chat.storyReplyOpen') + ': ' + title : detailLabel()}
          onClick={() => void open(storyId, author)}
          className="relative grid aspect-[9/16] w-24 max-w-full shrink-0 place-items-center overflow-hidden rounded-xl border-0 bg-muted p-0 text-muted-foreground transition-opacity enabled:cursor-pointer enabled:hover:opacity-90 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring disabled:cursor-default md:w-27"
          aria-busy={busy}>
          {image ? <img src={image} alt="" loading="lazy" decoding="async" referrerPolicy="no-referrer" className="absolute inset-0 size-full object-cover" onError={() => setFailedImage(url)} />
            : story?.text ? <span data-story-background={story.background ?? 'berry'} className="grid size-full place-items-center overflow-hidden p-2 text-center text-ui-caption font-semibold leading-snug text-white"><span className="line-clamp-7 break-words">{story.text}</span></span>
            : story?.attachment?.kind === 'video' ? <span className="flex flex-col items-center gap-1 p-2 text-ui-caption"><Play size={24} aria-hidden="true" />{trUi('chat.storyReplyVideo')}</span>
            : <span className="flex flex-col items-center gap-2 p-2 text-center text-ui-caption leading-snug">
                {busy ? <LoaderCircle size={20} className="motion-safe:animate-spin" aria-hidden="true" /> : <ImageOff size={20} aria-hidden="true" />}
                {detailLabel()}
              </span>}
        </button>
      </div>
    </div>
  )
  function detailLabel() {
    return busy ? trUi('chat.storyReplyLoading') : story ? trUi('chat.storyReplyOpen') : trUi('chat.storyReplyUnavailable')
  }
}
