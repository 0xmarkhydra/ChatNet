import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import { ArrowUpRight, ChevronRight, FilePenLine, FilePlus, ImagePlus, Type, X } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { listStoryDraftKeys, loadStoryDraft, deleteStoryDraft } from '../lib/storyDraftStorage'
import type { StoryDraft } from '../types'
import StoryDraftList, { type SavedStoryDraft } from './StoryDraftList'

type Props = {
  owner: string
  busy: boolean
  onClose: () => void
  onMedia: () => void
  onText: () => void
  onResume: (draft: SavedStoryDraft) => void
  children?: ReactNode
}

const card = 'group flex min-w-0 cursor-pointer items-center gap-3 rounded-xl border border-border bg-muted/30 p-3 text-left text-foreground outline-none transition-colors hover:border-primary/40 hover:bg-accent/50 focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-card disabled:cursor-not-allowed disabled:opacity-50 motion-reduce:transition-none sm:flex-col sm:items-stretch sm:gap-3 sm:p-4'

function Illustration({ text }: { text?: boolean }) {
  return <div aria-hidden="true" className={`flex size-12 shrink-0 items-center justify-center rounded-xl sm:h-32 sm:w-full ${text ? 'bg-secondary text-secondary-foreground' : 'bg-primary/10 text-primary'}`}>
    {text ? <Type className="size-6 sm:hidden"/> : <ImagePlus className="size-6 sm:hidden"/>}
    <svg viewBox="0 0 160 112" className="hidden h-full w-full max-w-44 sm:block" fill="none">
      {text ? <>
        <g transform="rotate(-12 68 56)"><rect x="35" y="12" width="66" height="88" rx="9" fill="currentColor" opacity=".12" stroke="currentColor" strokeOpacity=".2"/></g>
        <g transform="rotate(8 86 55)"><rect x="54" y="10" width="64" height="88" rx="9" fill="currentColor" opacity=".78"/><text x="86" y="54" textAnchor="middle" fontSize="28" fontWeight="700" className="fill-background">Aa</text><path d="M71 66h30M77 74h18" className="stroke-background" strokeWidth="3" strokeLinecap="round" opacity=".75"/></g>
        <path d="M131 12v16m-8-8h16" stroke="currentColor" strokeWidth="2" strokeLinecap="round" opacity=".55"/>
      </> : <>
        <g transform="rotate(-12 62 56)"><rect x="25" y="15" width="73" height="84" rx="9" className="fill-card" stroke="currentColor" strokeOpacity=".25" strokeWidth="2"/><circle cx="45" cy="36" r="8" fill="currentColor" opacity=".3"/><path d="M29 78l23-26 15 15 27-28v56H29Z" fill="currentColor" opacity=".36"/></g>
        <g transform="rotate(10 104 59)"><rect x="77" y="23" width="54" height="76" rx="9" fill="currentColor" opacity=".85"/><circle cx="104" cy="60" r="14" className="fill-background"/><path d="M101 53l10 7-10 7Z" fill="currentColor"/></g>
        <circle cx="133" cy="17" r="11" className="fill-card"/><path d="M128 17h10m-5-5v10" stroke="currentColor" strokeWidth="2" strokeLinecap="round"/>
      </>}
    </svg>
  </div>
}

export default function StoryCreationHub({ owner, busy, onClose, onMedia, onText, onResume, children }: Props) {
  const t = useUiTranslation()
  const dialog = useRef<HTMLDialogElement>(null)
  const heading = useRef<HTMLHeadingElement>(null)
  const [result, setResult] = useState<{ drafts: SavedStoryDraft[]; error: boolean } | null>(null)
  const [revision, setRevision] = useState(0)
  const [deleting, setDeleting] = useState<string | null>(null)
  const [actionError, setActionError] = useState(false)

  useLayoutEffect(() => {
    const element = dialog.current
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null
    element?.showModal()
    heading.current?.focus({ preventScroll: true })
    return () => { element?.close(); previous?.focus({ preventScroll: true }) }
  }, [])

  useEffect(() => {
    let live = true
    void (async () => {
      try {
        const keys = await listStoryDraftKeys(owner)
        const entries = await Promise.all(keys.map(async key => {
          const draft = await loadStoryDraft(key)
          return draft && draft.kind !== 'choose' ? { ...draft, storageKey: key } : null
        }))
        const drafts = entries.filter((draft): draft is SavedStoryDraft => draft !== null)
        drafts.sort((a, b) => (Date.parse(b.draftUpdatedAt ?? '') || 0) - (Date.parse(a.draftUpdatedAt ?? '') || 0))
        if (live) setResult({ drafts, error: false })
      } catch { if (live) setResult({ drafts: [], error: true }) }
    })()
    return () => { live = false }
  }, [owner, revision])

  async function remove(draft: SavedStoryDraft) {
    if (deleting || busy) return
    if (!window.confirm(t(draft.unconfirmed ? 'feed.storyHub.deleteUnconfirmedConfirm' : 'feed.storyHub.deleteConfirm'))) return
    setActionError(false)
    setDeleting(draft.storageKey)
    try {
      await deleteStoryDraft(draft.storageKey)
      setResult(current => current ? { ...current, drafts: current.drafts.filter(row => row.storageKey !== draft.storageKey) } : current)
    } catch { setActionError(true) }
    finally { setDeleting(null) }
  }

  const locked = busy || deleting !== null
  return <dialog ref={dialog} data-slot="story-creation-hub" aria-labelledby="story-hub-heading" aria-modal="true"
    className="fixed inset-x-0 top-auto bottom-0 m-0 max-h-[90dvh] w-full max-w-none overflow-y-auto overscroll-contain rounded-t-2xl border border-border bg-card p-0 text-foreground shadow-xl outline-none backdrop:bg-black/35 sm:inset-0 sm:m-auto sm:max-h-[calc(100dvh-2rem)] sm:w-[calc(100%-2rem)] sm:max-w-xl sm:rounded-2xl"
    onCancel={event => { if (event.target !== event.currentTarget) return; event.preventDefault(); if (!locked) onClose() }}
    onClick={event => { if (event.target !== event.currentTarget || locked) return; const r = event.currentTarget.getBoundingClientRect(); if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) onClose() }}>
    <div className="mx-auto mt-2 h-1 w-8 rounded-full bg-muted-foreground/30 sm:hidden" aria-hidden="true"/>
    <header className="flex items-start justify-between gap-3 border-b border-border px-5 py-4 sm:px-6">
      <div className="min-w-0">
        <h2 ref={heading} tabIndex={-1} id="story-hub-heading" className="m-0 text-xl font-bold tracking-tight outline-none">{t('feed.createStory')}</h2>
        <p className="mt-1 mb-0 text-sm text-muted-foreground">{t('feed.storyHub.subtitle')}</p>
      </div>
      <Button variant="ghost" size="icon" className="size-10 shrink-0 rounded-full bg-muted" aria-label={t('feed.closeStory')} disabled={locked} onClick={onClose}><X size={20}/></Button>
    </header>
    <div className="grid gap-5 px-5 pt-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] sm:px-6 sm:pb-6">
      <section className="grid gap-3">
        <h3 className="m-0 text-sm font-semibold">{t('feed.storyHub.newStory')}</h3>
        <div role="group" aria-label={t('common.ui.chooseStoryType')} className="grid gap-3 sm:grid-cols-2">
          {[{text:false,label:t('feed.storyHub.media'),description:t('feed.storyHub.mediaHint'),action:onMedia},{text:true,label:t('feed.storyHub.text'),description:t('feed.storyHub.textHint'),action:onText}].map(option => <button key={String(option.text)} type="button" className={card} disabled={locked} onClick={option.action}>
            <Illustration text={option.text}/>
            <div className="min-w-0 flex-1">
              <span className="block font-semibold">{option.label}</span>
              <span className="mt-1 block text-xs leading-relaxed text-muted-foreground">{option.description}</span>
            </div>
            <ChevronRight className="size-4 shrink-0 text-muted-foreground sm:hidden" aria-hidden="true"/>
            <ArrowUpRight className="hidden size-4 self-end text-muted-foreground group-hover:text-primary sm:block" aria-hidden="true"/>
          </button>)}
        </div>
      </section>
      <section className="grid gap-3 border-t border-border pt-4">
        <div className="flex h-6 items-center gap-2"><FilePenLine size={17} className="text-muted-foreground" aria-hidden="true"/><h3 className="m-0 text-sm font-semibold">{t('feed.storyHub.drafts')}</h3>{result && !result.error && <span className="ml-auto rounded-full bg-muted px-2 py-0.5 text-xs tabular-nums text-muted-foreground">{result.drafts.length}</span>}</div>
        {/* Keep the dialog and its cards stationary while IndexedDB resolves. Only this bounded region scrolls. */}
        <div className="h-24 min-h-0 overflow-hidden" data-slot="story-drafts-viewport">
        {!result ? <div role="status" aria-label={t('feed.storyHub.loading')} className="flex h-full items-center gap-3 rounded-xl bg-muted/40 p-3"><div className="size-11 rounded-lg bg-muted motion-safe:animate-pulse"/><div className="grid flex-1 gap-2"><div className="h-3 w-1/2 rounded bg-muted motion-safe:animate-pulse"/><div className="h-2 w-1/3 rounded bg-muted motion-safe:animate-pulse"/></div></div>
          : result.error ? <div role="alert" className="flex h-full flex-wrap items-center justify-between gap-2 overflow-auto rounded-xl bg-muted/40 p-3 text-sm text-muted-foreground">{t('feed.storyHub.loadError')}<Button variant="outline" size="sm" onClick={() => { setResult(null); setRevision(value => value + 1) }}>{t('common.retry')}</Button></div>
          : result.drafts.length ? <StoryDraftList drafts={result.drafts} disabled={locked} deleting={deleting} onResume={onResume} onDelete={draft => void remove(draft)}/>
          : <div className="flex h-full items-center gap-3 rounded-xl bg-muted/40 p-3"><div className="grid size-11 shrink-0 place-items-center rounded-lg bg-muted text-muted-foreground"><FilePlus size={20} aria-hidden="true"/></div><div><p className="m-0 text-sm font-medium">{t('feed.storyHub.empty')}</p><p className="mt-1 mb-0 text-xs text-muted-foreground">{t('feed.storyHub.emptyHint')}</p></div></div>}
        </div>
        {actionError && <p role="alert" className="m-0 text-xs text-destructive">{t('feed.storyHub.deleteError')}</p>}
      </section>
      {children}
    </div>
  </dialog>
}
