import { useUiTranslation } from '@/shared/i18n/locale'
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

type Props = { request: ApiRequest; username: string; owner?: boolean; className?: string; mobileProfile?: boolean }

function HighlightPreview({ item }: { item: Story }) {
  const media = item.attachment
  const thumbnail = 'aspect-[9/16] w-full rounded-xl'
  if (!media) return (
    <span data-story-background={item.background} className={`${thumbnail} grid box-border place-items-center overflow-hidden p-2 text-center text-ui-label font-medium leading-snug text-white`}>
      <span className="line-clamp-3 wrap-anywhere">{item.text}</span>
    </span>
  )
  if (media.kind === 'video') return <video src={media.url} muted playsInline preload="metadata" aria-hidden="true"
    className={`${thumbnail} block bg-black object-contain`} />
  return <img src={media.url} alt="" loading="lazy" className={`${thumbnail} block bg-black object-contain`} />
}

export default function StoryHighlights({ request, username, owner = false, className, mobileProfile = false }: Props) {
  const trUi = useUiTranslation()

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
    void readStoryHighlights(request, username, controller.signal).then(result => {
      if (!controller.signal.aborted) setItems(result)
    }).catch(() => {
      if (!controller.signal.aborted) setRefreshError(true)
    })
    return () => controller.abort()
  }, [request, username, revision])


  function refresh() {
    setRefreshError(false)
    setRevision(value => value + 1)
  }

  async function remove(id: number) {
    if (busy) return
    setBusy(true)
    setError('')
    try {
      await changeStoryHighlight(request, id)
      setItems(current => current?.filter(item => item.id !== id) ?? null)
      setManagementId(null)
      refresh()
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Không thể gỡ Tin nổi bật.')
    } finally {
      setBusy(false)
    }
  }

  const strip = useRef<HTMLUListElement>(null)
  useStoryAudioPreload(items ?? EMPTY_HIGHLIGHTS, strip)
  const full = mobileProfile
  const managedItem = items?.find(item => item.id === managementId)
  function selectManagement(id: number | null) {
    setManagementId(id)
    setConfirmRemove(false)
    setEdit(false)
    setError('')
  }
  const activeStory = items?.find(item => item.id === activeStoryId)
  if (!owner && activeStoryId === null && (!items || items.length === 0)) return null
  return (
    <section className={cn('min-w-0 bg-card text-foreground', full ? 'py-ui-1' : 'rounded-ui-lg border border-solid border-border p-ui-4', className)} aria-label={trUi("feed.highlights")}>
      <h2 className={cn("m-0 mb-3", full ? "text-[length:var(--soco-type-section)]! font-semibold! tracking-[-0.3px] text-foreground!" : "text-ui-section font-semibold")}>{trUi("feed.highlights")}</h2>
      {refreshError ? <div><p role="status">Không tải được Tin nổi bật.</p><Button size={full ? "lg" : "sm"} type="button" variant="outline" onClick={refresh}>{trUi("common.reload")}</Button></div>
        : !items ? <p role="status" className={full ? "min-h-46" : undefined}>{trUi("common.loading")}</p>
        : items.length === 0 && <p className={cn("text-sm", full ? "text-foreground/80" : "text-muted-foreground")}>Mở Story của bạn và chọn “Thêm vào Tin nổi bật” để giữ tin trên hồ sơ.</p>}
      {items && items.length > 0 && (
        <ul ref={strip} role="list" className={cn("m-0 mt-2 grid list-none grid-flow-col gap-ui-2 overflow-x-auto overscroll-x-contain p-1", "auto-cols-[calc((100%_-_1rem)/3)] [scrollbar-width:none] snap-x snap-proximity")}>
          {items.map(item => (
            <li key={item.id} className="relative min-w-0 snap-start">
              <button type="button" aria-label={item.title} data-story-audio-id={item.id}
                onPointerEnter={() => preloadStoryAudio(item.music, 'intent')} onFocus={() => preloadStoryAudio(item.music, 'intent')}
                onClick={() => { startPreparedStoryAudio(item.music); setActiveStoryId(item.id) }}
                className="grid w-full min-w-0 cursor-pointer appearance-none gap-1.5 rounded-xl border-0! bg-transparent! p-0! text-center font-sans text-foreground focus-visible:outline-2 focus-visible:outline-offset-1 focus-visible:outline-ring">
                <HighlightPreview item={item} />
                <span className="line-clamp-2 wrap-anywhere px-0.5 text-sm font-semibold leading-snug">{item.title}</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {owner && Boolean(items?.length) && (
        <Dialog open={managementOpen} onOpenChange={open => {
          if (!open && busy) return
          setManagementOpen(open)
          selectManagement(null)
        }}>
          <DialogTrigger asChild>
            <Button type="button" variant="secondary" className="mt-3 w-full min-h-10 rounded-lg font-semibold">
              {trUi('feed.storyEditor.editHighlights')}
            </Button>
          </DialogTrigger>
          <DialogContent>
            <DialogTitle>Quản lý Tin nổi bật</DialogTitle>
            <DialogDescription>{managedItem?.title ?? trUi('feed.storyEditor.selectHighlight')}</DialogDescription>
            {error && <p role="alert">{error}</p>}
            {!managedItem ? (
              <div className="grid max-h-[55vh] gap-2 overflow-y-auto">
                {items?.map(item => (
                  <Button key={item.id} type="button" variant="outline" className="h-auto min-h-10 justify-start whitespace-normal text-left" onClick={() => selectManagement(item.id)}>{item.title}</Button>
                ))}
              </div>
            ) : (
              <div className="grid gap-3">
                <Button type="button" variant="ghost" disabled={busy} onClick={() => selectManagement(null)}>{trUi('feed.storyEditor.backToList')}</Button>
                {edit ? <StoryHighlightEditor request={request} storyId={managedItem.id} initialTitle={managedItem.title} onSaved={() => {
                  setEdit(false)
                  refresh()
                }} /> : <Button type="button" variant="outline" disabled={busy || confirmRemove} onClick={() => setEdit(true)}>Đổi tên</Button>}
                {confirmRemove ? <div className="grid gap-2">
                  <p>Gỡ tin khỏi hồ sơ? Story chưa hết hạn vẫn xuất hiện trong danh sách Story thường.</p>
                  <div className="flex flex-wrap gap-2">
                    <Button type="button" disabled={busy} onClick={() => void remove(managedItem.id)}>Xác nhận gỡ</Button>
                    <Button type="button" variant="outline" disabled={busy} onClick={() => setConfirmRemove(false)}>{trUi("common.keep")}</Button>
                  </div>
                </div> : <Button type="button" variant="outline" disabled={busy || edit} onClick={() => setConfirmRemove(true)}>Gỡ khỏi Tin nổi bật</Button>}
              </div>
            )}
          </DialogContent>
        </Dialog>
      )}
      {activeStoryId !== null && !activeStory && createPortal(
        <StoryRouteStatus state={refreshError ? 'error' : items ? 'ready' : 'loading'} onClose={() => setActiveStoryId(null)} onRetry={refresh} />,
        document.body,
      )}
      {items && activeStory && createPortal(
        <StoryViewer mode="highlight" title={activeStory.title} activeStory={activeStory}
          stories={items} setActiveStoryId={setActiveStoryId} />,
        document.body,
      )}
    </section>
  )
}
