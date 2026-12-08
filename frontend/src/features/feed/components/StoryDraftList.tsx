import { useEffect, useRef } from 'react'
import { FileVideo, Image, LoaderCircle, Trash2, Type } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import type { StoryDraft } from '../types'

export type SavedStoryDraft = Exclude<StoryDraft, { kind: 'choose' }> & { storageKey: string }

function isVideo(file: File) { return file.type.startsWith('video/') || /\.(mp4|mov|webm|m4v)$/i.test(file.name) }

function DraftThumbnail({ draft }: { draft: SavedStoryDraft }) {
  const image = useRef<HTMLImageElement>(null)
  const file = draft.kind === 'media' ? draft.file : undefined
  const video = file ? isVideo(file) : false
  useEffect(() => {
    const element = image.current
    if (!element || !file || video) return
    const url = URL.createObjectURL(file)
    element.hidden = false
    element.src = url
    return () => { element.removeAttribute('src'); URL.revokeObjectURL(url) }
  }, [file, video])
  return <div aria-hidden="true" className="relative grid h-16 w-12 shrink-0 place-items-center overflow-hidden rounded-lg bg-muted text-muted-foreground" data-story-background={draft.kind === 'text' ? draft.input?.background ?? 'berry' : undefined}>
    {draft.kind === 'text' ? <span className="line-clamp-3 break-all px-1 text-center text-xs font-semibold text-white">{draft.input?.text.trim() || <Type size={20}/>}</span>
      : video ? <FileVideo size={23}/> : <><Image size={20}/><img ref={image} alt="" className="absolute inset-0 size-full object-cover" onError={event => event.currentTarget.hidden = true}/></>}
  </div>
}

export default function StoryDraftList({ drafts, disabled, deleting, onResume, onDelete }: {
  drafts: SavedStoryDraft[]
  disabled: boolean
  deleting: string | null
  onResume: (draft: SavedStoryDraft) => void
  onDelete: (draft: SavedStoryDraft) => void
}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  return <ul className="m-0 grid h-full list-none content-start gap-1 overflow-y-auto overscroll-contain p-0 [scrollbar-gutter:stable]">
    {drafts.map(draft => {
      const title = t(draft.kind === 'text' ? 'feed.storyHub.textDraft' : isVideo(draft.file) ? 'feed.storyHub.videoDraft' : 'feed.storyHub.imageDraft')
      const date = draft.draftUpdatedAt ? formatUiDate(draft.draftUpdatedAt, locale, { dateStyle: 'medium', timeStyle: 'short' }) : ''
      return <li key={draft.storageKey} className="flex min-w-0 items-center gap-2 rounded-xl border border-border p-2 sm:gap-3">
        <DraftThumbnail draft={draft}/>
        <div className="min-w-0 flex-1">
          <p className="m-0 truncate text-sm font-semibold">{title}</p>
          {date && <p className="mt-0.5 mb-0 truncate text-xs text-muted-foreground">{date}</p>}
          {draft.unconfirmed && <p className="mt-0.5 mb-0 text-xs text-muted-foreground">{t('feed.storyUnconfirmed')}</p>}
        </div>
        <Button variant="outline" size="sm" className="min-h-10 shrink-0 px-2.5 text-xs" disabled={disabled} onClick={() => onResume(draft)}>{t('feed.storyHub.resume')}</Button>
        <Button variant="ghost" size="icon" className="size-10 shrink-0 text-muted-foreground hover:text-destructive" aria-label={t('feed.storyHub.delete')} disabled={disabled} onClick={() => onDelete(draft)}>{deleting === draft.storageKey ? <LoaderCircle size={17} className="motion-safe:animate-spin"/> : <Trash2 size={17}/>}</Button>
      </li>
    })}
  </ul>
}
