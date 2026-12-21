import { ChevronLeft, ChevronRight, Images, PencilLine, Plus } from 'lucide-react'
import { useUiTranslation, formatUiNumber, useUiLocale } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import type { Story } from '../types'
import type { ApiRequest } from '@/shared/types/api'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { changeStoryHighlight, readStoryHighlights, type StoryHighlight } from '../api/stories'
import StoryHighlightEditor from './StoryHighlightEditor'
import { useStoryViewerRoute } from '../hooks/useStoryViewerRoute'
import StoryRouteStatus from './StoryRouteStatus'
import StoryViewer from './StoryViewer'
import { preloadStoryAudio, startPreparedStoryAudio } from '../lib/storyAudioCache'
import { useStoryAudioPreload } from '../hooks/useStoryAudioPreload'
import '../styles/story-text.css'

const EMPTY_HIGHLIGHTS: Story[] = []

type Props = {
  onCreateStory?: () => void
  request: ApiRequest
  username: string
  owner?: boolean
  className?: string
  mobileProfile?: boolean
}

function HighlightPreview({ item }: { item: Story }) {
  const media = item.attachment
  const thumbnail = 'aspect-[9/16] md:aspect-[3/4] w-full rounded-xl'
  if (!media)
    return (
      <span
        data-story-background={item.background}
        className={`${thumbnail} grid box-border place-items-center overflow-hidden px-2 pt-2 pb-9 text-center text-ui-label font-medium leading-snug text-white`}
      >
        <span className="line-clamp-3 wrap-anywhere">{item.text}</span>
      </span>
    )
  if (media.kind === 'video')
    return (
      <video
        src={media.url}
        muted
        playsInline
        preload="metadata"
        aria-hidden="true"
        className={`${thumbnail} block bg-black object-cover motion-safe:transition-transform motion-safe:group-hover:scale-105`}
      />
    )
  return (
    <img
      src={media.url}
      alt=""
      loading="lazy"
      className={`${thumbnail} block bg-black object-cover motion-safe:transition-transform motion-safe:group-hover:scale-105`}
    />
  )
}

export default function StoryHighlights({
  onCreateStory,
  request,
  username,
  owner = false,
  className,
  mobileProfile = false,
}: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()

  const [items, setItems] = useState<StoryHighlight[] | null>(null)
  const [revision, setRevision] = useState(0)
  const { activeStoryId, setActiveStoryId } = useStoryViewerRoute(username)
  const [managementOpen, setManagementOpen] = useState(false)
  const [managementId, setManagementId] = useState<number | null>(null)
  const [confirmRemove, setConfirmRemove] = useState(false)
  const [edit, setEdit] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [refreshError, setRefreshError] = useState(false)

  useEffect(() => {
    const controller = new AbortController()
    void readStoryHighlights(request, username, controller.signal)
      .then((result) => {
        if (!controller.signal.aborted) setItems(result)
      })
      .catch(() => {
        if (!controller.signal.aborted) setRefreshError(true)
      })
    return () => controller.abort()
  }, [request, username, revision])

  function refresh() {
    setRefreshError(false)
    setRevision((value) => value + 1)
  }

  async function remove(id: number) {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      await changeStoryHighlight(request, id)
      setItems((current) => current?.filter((item) => item.id !== id) ?? null)
      setManagementId(null)
      refresh()
    } catch (err) {
      setError(err instanceof Error ? err.message : trUi('feed.highlightRemoveError'))
    } finally {
      setBusy(false)
    }
  }

  const strip = useRef<HTMLUListElement>(null)
  useStoryAudioPreload(items ?? EMPTY_HIGHLIGHTS, strip)
  const full = mobileProfile
  const managedItem = items?.find((item) => item.id === managementId)
  function selectManagement(id: number | null) {
    setManagementId(id)
    setConfirmRemove(false)
    setEdit(false)
    setError('')
  }
  const activeStory = items?.find((item) => item.id === activeStoryId)
  if (!owner && activeStoryId === null && (!items || items.length === 0)) return null
  return (
    <section
      className={cn(
        'min-w-0 bg-card text-foreground',
        full ? 'py-ui-1' : 'rounded-ui-lg border border-solid border-border-subtle p-4! shadow-none!',
        className,
      )}
      aria-label={trUi('feed.highlights')}
    >
      <Dialog
        open={managementOpen}
        onOpenChange={(open) => {
          if (!open && busy) return
          setManagementOpen(open)
          selectManagement(null)
        }}
      >
        <header className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <h2 className="m-0 flex items-center gap-2 text-ui-section font-semibold tracking-tight text-foreground!">
            {trUi('feed.highlights')}
            {!!items?.length && (
              <span className="rounded-full bg-muted px-2 py-0.5 text-ui-caption font-medium text-muted-foreground">
                {formatUiNumber(items.length, locale)}
              </span>
            )}
          </h2>
          <div className="flex items-center gap-1">
            {items &&
              items.length > 3 &&
              ([-1, 1] as const).map((step) => (
                <Button
                  key={step}
                  size="icon"
                  variant="ghost"
                  className="size-9 rounded-full! text-muted-foreground"
                  aria-label={trUi(step < 0 ? 'common.ui.previousStory' : 'common.ui.nextStory')}
                  onClick={() => {
                    const el = strip.current
                    if (!el) return
                    const end = el.scrollWidth - el.clientWidth
                    const atEdge = step < 0 ? el.scrollLeft <= 1 : el.scrollLeft >= end - 1
                    el.scrollTo({
                      left: atEdge ? (step < 0 ? end : 0) : el.scrollLeft + step * el.clientWidth,
                    })
                  }}
                >
                  {step < 0 ? <ChevronLeft /> : <ChevronRight />}
                </Button>
              ))}
            {owner && !!items?.length && (
              <DialogTrigger asChild>
                <Button
                  variant="ghost"
                  size="icon"
                  className="size-9 rounded-full! bg-accent text-primary"
                  title={trUi('feed.storyEditor.editHighlights')}
                >
                  <PencilLine size={17} />
                  <span className="sr-only">{trUi('feed.storyEditor.editHighlights')}</span>
                </Button>
              </DialogTrigger>
            )}
          </div>
        </header>
        {refreshError ? (
          <div>
            <p role="status">{trUi('feed.highlightLoadError')}</p>
            <Button type="button" variant="outline" onClick={refresh}>
              {trUi('common.reload')}
            </Button>
          </div>
        ) : !items ? (
          <p role="status" className="text-ui-label text-muted-foreground">
            {trUi('common.loading')}
          </p>
        ) : (
          items.length === 0 && (
            <div className="flex min-w-0 items-center gap-4 rounded-ui-lg bg-linear-to-br from-accent/80 to-muted p-4">
              <span aria-hidden="true" className="relative ms-1 grid h-20 w-14 shrink-0 place-items-center">
                <span className="absolute inset-0 -rotate-12 rounded-ui-md border-2 border-white bg-primary/20 shadow-ui-sm" />
                <span className="absolute inset-0 grid rotate-6 place-items-center rounded-ui-md border-2 border-white bg-linear-to-b from-primary/75 to-primary text-white shadow-ui-sm">
                  <Images size={24} />
                </span>
              </span>
              <div className="grid min-w-0 justify-items-start gap-2">
                <p className="m-0 text-ui-label leading-relaxed">{trUi('feed.highlightHint')}</p>
                {owner && onCreateStory && (
                  <Button
                    type="button"
                    size="sm"
                    variant="ghost"
                    className="min-h-9 bg-card px-3 text-primary"
                    onClick={onCreateStory}
                  >
                    <Plus size={16} />
                    {trUi('feed.createStoryAlt')}
                  </Button>
                )}
              </div>
            </div>
          )
        )}
        {items && items.length > 0 && (
          <ul
            ref={strip}
            role="list"
            className="m-0 grid list-none auto-cols-[calc((100%_-_1rem)/3)] grid-flow-col gap-2 overflow-x-auto overscroll-x-contain p-0.5 snap-x snap-mandatory motion-safe:scroll-smooth [scrollbar-width:none]"
          >
            {items.map((item) => (
              <li key={item.id} className="relative min-w-0 snap-start">
                <button
                  type="button"
                  aria-label={item.title}
                  data-story-audio-id={item.id}
                  onPointerEnter={() => preloadStoryAudio(item.music, 'intent')}
                  onFocus={() => preloadStoryAudio(item.music, 'intent')}
                  onClick={() => {
                    startPreparedStoryAudio(item.music)
                    setActiveStoryId(item.id)
                  }}
                  className="story-highlight-preview group relative block w-full min-w-0 cursor-pointer appearance-none overflow-hidden rounded-xl text-start font-sans focus-visible:outline-2 focus-visible:outline-ring"
                >
                  <HighlightPreview item={item} />
                  <span className="absolute inset-x-0 bottom-0 bg-linear-to-t from-black/85 to-transparent px-2 pt-9 pb-2.5 text-ui-label font-semibold leading-snug text-white">
                    <span className="line-clamp-2 wrap-anywhere">{item.title}</span>
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {owner && Boolean(items?.length) && (
          <DialogContent>
            <DialogTitle>{trUi('feed.highlightManage')}</DialogTitle>
            <DialogDescription>
              {managedItem?.title ?? trUi('feed.storyEditor.selectHighlight')}
            </DialogDescription>
            {error && <p role="alert">{error}</p>}
            {!managedItem ? (
              <div className="grid max-h-[55vh] gap-2 overflow-y-auto">
                {items?.map((item) => (
                  <Button
                    key={item.id}
                    type="button"
                    variant="outline"
                    className="h-auto min-h-10 justify-start whitespace-normal text-left"
                    onClick={() => selectManagement(item.id)}
                  >
                    {item.title}
                  </Button>
                ))}
              </div>
            ) : (
              <div className="grid gap-3">
                <Button type="button" variant="ghost" disabled={busy} onClick={() => selectManagement(null)}>
                  {trUi('feed.storyEditor.backToList')}
                </Button>
                {edit ? (
                  <StoryHighlightEditor
                    request={request}
                    storyId={managedItem.id}
                    initialTitle={managedItem.title}
                    onSaved={() => {
                      setEdit(false)
                      refresh()
                    }}
                  />
                ) : (
                  <Button
                    type="button"
                    variant="outline"
                    disabled={busy || confirmRemove}
                    onClick={() => setEdit(true)}
                  >
                    {trUi('feed.highlightRename')}
                  </Button>
                )}
                {confirmRemove ? (
                  <div className="grid gap-2">
                    <p>{trUi('feed.highlightConfirm')}</p>
                    <div className="flex flex-wrap gap-2">
                      <Button type="button" disabled={busy} onClick={() => void remove(managedItem.id)}>
                        {trUi('feed.highlightConfirmAction')}
                      </Button>
                      <Button
                        type="button"
                        variant="outline"
                        disabled={busy}
                        onClick={() => setConfirmRemove(false)}
                      >
                        {trUi('common.keep')}
                      </Button>
                    </div>
                  </div>
                ) : (
                  <Button
                    type="button"
                    variant="outline"
                    disabled={busy || edit}
                    onClick={() => setConfirmRemove(true)}
                  >
                    {trUi('feed.highlightRemove')}
                  </Button>
                )}
              </div>
            )}
          </DialogContent>
        )}
      </Dialog>
      {activeStoryId !== null &&
        !activeStory &&
        createPortal(
          <StoryRouteStatus
            state={refreshError ? 'error' : items ? 'ready' : 'loading'}
            onClose={() => setActiveStoryId(null)}
            onRetry={refresh}
          />,
          document.body,
        )}
      {items &&
        activeStory &&
        createPortal(
          <StoryViewer
            mode="highlight"
            title={activeStory.title}
            activeStory={activeStory}
            stories={items}
            setActiveStoryId={setActiveStoryId}
          />,
          document.body,
        )}
    </section>
  )
}
