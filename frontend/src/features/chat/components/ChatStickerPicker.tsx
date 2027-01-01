import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useMemo, useRef, useState } from 'react'
import { Heart, X } from 'lucide-react'
import { getGiphyByIds, giphyConfigured, searchGiphyPage, type GiphyItem } from '../api/giphy'
import { fetchStickerPacks, setStickerFavorite } from '../api/stickers'
import type { ApiRequest } from '@/shared/types/api'
import {
  defaultStickerPacks,
  bundledSticker,
  fetchStickerFile,
  matchCatalogSticker,
  resolvePackName,
  resolveStickerImage,
  resolveStickerLabel,
  type CatalogSticker,
  type StickerPack,
} from '../utils/soviStickers'
import CreateStickerPanel from './CreateStickerPanel'
import PersonalStickerPanel from './PersonalStickerPanel'

type Props = { request?: ApiRequest; onSelect: (file: File) => void; onSelectCatalog?: (slug: string, captionVi: boolean) => void; onSelectOnline?: (url: string) => void; disabled: boolean; userId?: number }
type Library = { recent: string[]; favorites: string[] }
type Tab = 'sovi' | 'discover' | 'recent' | 'favorites' | 'personal' | 'create'
type KindFilter = 'all' | 'sticker' | 'meme'

const giphyPrefix = 'giphy-'
const validId = (id: unknown): id is string =>
  typeof id === 'string' && /^(?:giphy-[A-Za-z0-9_-]{1,80}|[a-z0-9_-]{1,64})$/.test(id)

function readLibrary(key: string): Library {
  try {
    const value = JSON.parse(localStorage.getItem(key) || '{}') as Partial<Library>
    const ids = (items: unknown, max: number) => Array.isArray(items) ? [...new Set(items.filter(validId))].slice(0, max) : []
    return { recent: ids(value.recent, 30), favorites: ids(value.favorites, 100) }
  } catch { return { recent: [], favorites: [] } }
}

export default function ChatStickerPicker({ request, onSelect, onSelectCatalog, onSelectOnline, disabled, userId }: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const onlineEnabled = giphyConfigured && Boolean(onSelectOnline)
  const storageKey = 'soco.stickers.' + (userId ?? 'guest')
  const [library, setLibrary] = useState(() => readLibrary(storageKey))
  const [tab, setTab] = useState<Tab>('sovi')
  const [selectedPack, setSelectedPack] = useState<string>('all')
  const [kindFilter, setKindFilter] = useState<KindFilter>('all')
  const [memeCaptionVi, setMemeCaptionVi] = useState(() => locale.startsWith('vi'))
  const [rendition, setRendition] = useState<'still' | 'animated'>('still')
  const [query, setQuery] = useState('')
  const [offset, setOffset] = useState(0)
  const [retry, setRetry] = useState(0)
  const [busySlug, setBusySlug] = useState<string | null>(null)
  const [previewSticker, setPreviewSticker] = useState<CatalogSticker | null>(null)
  const [sendError, setSendError] = useState('')
  const [packs, setPacks] = useState<StickerPack[]>(defaultStickerPacks)
  const [remote, setRemote] = useState<{ key: string; items: GiphyItem[]; nextOffset: number | null; error?: string }>()
  const mountedRef = useRef(true)
  useEffect(() => {
    mountedRef.current = true
    return () => { mountedRef.current = false }
  }, [])

  // Load backend sticker catalog when authenticated; keep offline Sovi pack on failure.
  useEffect(() => {
    if (!request) return
    let active = true
    void fetchStickerPacks(request).then(result => {
      if (!active) return
      if (result.packs.length > 0) setPacks(result.packs)
      if (result.favoriteSlugs.length > 0) {
        setLibrary(prev => {
          const giphyFavs = prev.favorites.filter(id => id.startsWith(giphyPrefix))
          const merged = [...new Set([...result.favoriteSlugs, ...giphyFavs])].slice(0, 100)
          const next = { ...prev, favorites: merged }
          try { localStorage.setItem(storageKey, JSON.stringify(next)) } catch { /* Storage unavailable. */ }
          return next
        })
      }
    }, () => { /* Offline or unavailable: keep built-in Sovi pack. */ })
    return () => { active = false }
  }, [request, storageKey])

  const catalogStickers = useMemo(() => packs.flatMap(pack => pack.stickers), [packs])
  const catalogBySlug = useMemo(() => new Map(catalogStickers.map(item => [item.slug, item])), [catalogStickers])

  const saved = useMemo(() => tab === 'recent' || tab === 'favorites' ? library[tab] : [], [tab, library])
  const savedGiphyIds = saved.filter(id => id.startsWith(giphyPrefix)).map(id => id.slice(giphyPrefix.length)).join(',')
  const remoteKey = JSON.stringify([tab, query, offset, retry, savedGiphyIds])
  const needsRemote = onlineEnabled && (tab === 'discover' || ((tab === 'recent' || tab === 'favorites') && savedGiphyIds !== ''))
  const current = needsRemote && remote?.key === remoteKey ? remote : undefined
  useEffect(() => {
    if (!needsRemote) return
    const controller = new AbortController()
    const timer = window.setTimeout(() => {
      const req = tab === 'discover'
        ? searchGiphyPage('stickers', query, controller.signal, offset)
        : getGiphyByIds(savedGiphyIds.split(','), controller.signal).then(items => ({ items, nextOffset: null }))
      void req.then(result => {
        if (!controller.signal.aborted) setRemote({ key: remoteKey, ...result })
      }, (reason: unknown) => {
        if (!controller.signal.aborted) setRemote({ key: remoteKey, items: [], nextOffset: null, error: reason instanceof Error ? reason.message : trUi('chat.stickerSendFailed') })
      })
    }, tab === 'discover' ? 300 : 0)
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [needsRemote, tab, query, offset, savedGiphyIds, remoteKey, trUi])

  function save(next: Library) {
    setLibrary(next)
    try { localStorage.setItem(storageKey, JSON.stringify(next)) } catch { /* Storage unavailable. */ }
  }
  function favorite(id: string) {
    const isAdding = !library.favorites.includes(id)
    save({ ...library, favorites: isAdding ? [id, ...library.favorites].slice(0, 100) : library.favorites.filter(value => value !== id) })
    if (!id.startsWith(giphyPrefix) && request && catalogBySlug.has(id)) {
      void setStickerFavorite(request, id, isAdding).catch(() => { /* Local state stays responsive offline. */ })
    }
  }
  function remember(id: string) {
    save({ ...library, recent: [id, ...library.recent.filter(value => value !== id)].slice(0, 30) })
  }
  function changeTab(next: Tab) { setTab(next); setOffset(0); setQuery(''); setSendError(''); setPreviewSticker(null) }

  async function selectCatalogSticker(item: CatalogSticker) {
    if (disabled || busySlug) return
    if (onSelectCatalog && bundledSticker(item.slug)) {
      remember(item.slug)
      setPreviewSticker(null)
      onSelectCatalog(item.slug, Boolean(item.memeViUrl && memeCaptionVi))
      return
    }
    setBusySlug(item.slug)
    setSendError('')
    try {
      const url = resolveStickerImage(item, memeCaptionVi)
      const file = await fetchStickerFile(url, item.slug)
      if (!mountedRef.current) return
      remember(item.slug)
      setPreviewSticker(null)
      onSelect(file)
    } catch {
      if (mountedRef.current) setSendError(trUi('chat.stickerSendFailed'))
    } finally {
      if (mountedRef.current) setBusySlug(null)
    }
  }

  const shownCatalog = useMemo(() => {
    const base = tab === 'sovi'
      ? catalogStickers.filter(item =>
          (selectedPack === 'all' || item.packSlug === selectedPack) &&
          (kindFilter === 'all' || item.kind === kindFilter))
      : (tab === 'recent' || tab === 'favorites')
        ? saved.flatMap(id => { const item = catalogBySlug.get(id); return item ? [item] : [] })
        : []
    return base.filter(item => matchCatalogSticker(item, query))
  }, [tab, catalogStickers, catalogBySlug, selectedPack, kindFilter, saved, query])

  const online = (current?.items ?? []).flatMap(item => rendition === 'animated' ? [item] : item.stillUrl && item.stillPreview ? [{ ...item, url: item.stillUrl, preview: item.stillPreview }] : [])
  const favoriteButton = (id: string, label: string) => <button type="button" disabled={disabled} aria-label={trUi('chat.stickerFavoriteItem', { name: label })}
    aria-pressed={library.favorites.includes(id)} onClick={() => favorite(id)}
    className="absolute right-0 top-0 flex size-7 items-center justify-center rounded-ui-sm border-0 bg-card/90 text-muted-foreground aria-pressed:text-primary">
    <Heart size={14} fill={library.favorites.includes(id) ? 'currentColor' : 'none'} />
  </button>
  const gridClass = 'grid grid-cols-4 content-start gap-ui-2'
  const itemClass = 'flex aspect-square w-full min-h-control-touch cursor-pointer items-center justify-center rounded-ui-md border-0 bg-transparent p-ui-1 hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50'
  const pillClass = 'min-h-control-touch flex-1 rounded-ui-md border-0 bg-transparent px-ui-1 text-ui-label text-foreground aria-pressed:bg-accent aria-pressed:text-primary'
  const hasMemeInView = (tab === 'sovi' && kindFilter !== 'sticker' && shownCatalog.some(item => Boolean(item.memeViUrl))) || shownCatalog.some(item => item.kind === 'meme')

  return <div className="flex min-h-0 flex-1 flex-col gap-ui-2 p-ui-2">
    <div className="flex shrink-0 flex-wrap gap-ui-1" role="group" aria-label={trUi('chat.selectSticker')}>
      {([
        ['sovi', trUi('chat.stickerPackSovi')],
        ['discover', trUi('chat.stickerTabDiscover')],
        ['recent', trUi('chat.stickerTabRecent')],
        ['favorites', trUi('chat.stickerTabFavorites')],
        ['personal', trUi('chat.stickerTabPersonal')],
        ['create', trUi('chat.stickerTabCreate')],
      ] as const).map(([id, label]) =>
        <button type="button" key={id} aria-pressed={tab === id} onClick={() => changeTab(id)} className={pillClass}>{label}</button>)}
    </div>
    {tab === 'create' ? (
      request ? <CreateStickerPanel userId={userId} request={request} disabled={disabled} onSelect={onSelect} /> : <p role="status">{trUi('chat.stickerAiUnavailable')}</p>
    ) : tab === 'personal' ? (
      <PersonalStickerPanel key={userId ?? 'guest'} userId={userId} disabled={disabled} onSelect={onSelect} />
    ) : <>
      {tab === 'sovi' && <div className="flex shrink-0 gap-ui-1 overflow-x-auto overscroll-contain pb-ui-0.5" role="group" aria-label={trUi('chat.stickerPackSovi')}>
        <button
          type="button"
          aria-pressed={selectedPack === 'all'}
          onClick={() => setSelectedPack('all')}
          className="min-h-control-touch shrink-0 rounded-ui-md border border-border bg-card px-ui-2 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
        >
          {trUi('chat.stickerPackAll')}
        </button>
        {packs.map(pack => {
          const packName = resolvePackName(pack, locale)
          return (
            <button
              key={pack.slug}
              type="button"
              aria-pressed={selectedPack === pack.slug}
              title={packName}
              onClick={() => setSelectedPack(pack.slug)}
              className="flex min-h-control-touch shrink-0 items-center gap-ui-1 rounded-ui-md border border-border bg-card px-ui-2 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
            >
              {pack.coverUrl && <img src={pack.coverUrl} alt="" draggable={false} className="size-6 object-contain" />}
              <span className="max-w-20 truncate">{packName.split('—')[0]?.trim() || packName}</span>
            </button>
          )
        })}
      </div>}
      {tab === 'sovi' && <div className="flex shrink-0 gap-ui-1" role="group" aria-label={trUi('chat.stickerType')}>
        {([
          ['all', trUi('chat.stickerFilterAll')],
          ['sticker', trUi('chat.stickerFilterSticker')],
          ['meme', trUi('chat.stickerFilterMeme')],
        ] as const).map(([id, label]) =>
          <button key={id} type="button" aria-pressed={kindFilter === id} onClick={() => setKindFilter(id)} className={pillClass}>{label}</button>)}
      </div>}
      {tab === 'sovi' && hasMemeInView && <div className="flex shrink-0 gap-ui-1" role="group" aria-label={trUi('chat.stickerFilterMeme')}>
        <button type="button" aria-pressed={!memeCaptionVi} onClick={() => setMemeCaptionVi(false)} className={pillClass}>{trUi('chat.stickerCaptionClean')}</button>
        <button type="button" aria-pressed={memeCaptionVi} onClick={() => setMemeCaptionVi(true)} className={pillClass}>{trUi('chat.stickerCaptionVi')}</button>
      </div>}
      {tab !== 'sovi' && <div className="flex shrink-0 gap-ui-1" role="group" aria-label={trUi('chat.stickerType')}>
        {([['still', trUi('chat.stickerTypeStill')], ['animated', trUi('chat.stickerTypeAnimated')]] as const).map(([id, label]) =>
          <button key={id} type="button" aria-pressed={rendition === id} onClick={() => setRendition(id)} className={pillClass}>{label}</button>)}
      </div>}
      <div className="flex shrink-0 gap-ui-1">
        <input type="search" aria-label={trUi('chat.stickerSearch')} placeholder={trUi('chat.stickerPlaceholder')} value={query} maxLength={50}
          onChange={event => { setQuery(event.target.value); setOffset(0) }}
          className="min-h-control-touch min-w-0 flex-1 rounded-ui-md border border-border bg-card px-ui-3 text-foreground" />
      </div>
      <div className="min-h-0 max-h-64 flex-1 overflow-y-auto overscroll-contain">
        {sendError && <p role="alert" className="text-ui-label text-danger">{sendError}</p>}
        {previewSticker && (
          <div
            role="dialog"
            aria-label={resolveStickerLabel(previewSticker, locale)}
            className="mb-ui-2 flex flex-col items-center gap-ui-2 rounded-ui-lg border border-border bg-card p-ui-3 shadow-sm"
          >
            <div className="flex w-full items-center justify-between gap-ui-2">
              <strong className="truncate text-ui-label text-foreground">{resolveStickerLabel(previewSticker, locale)}</strong>
              <button
                type="button"
                aria-label={trUi('chat.stickerPreviewClose')}
                onClick={() => setPreviewSticker(null)}
                className="flex min-h-control-touch min-w-control-touch shrink-0 items-center justify-center rounded-ui-md border-0 bg-transparent text-muted-foreground hover:bg-accent hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring"
              >
                <X size={16} aria-hidden="true" />
              </button>
            </div>
            <img
              src={resolveStickerImage(previewSticker, memeCaptionVi)}
              alt={resolveStickerLabel(previewSticker, locale)}
              draggable={false}
              className="size-40 object-contain"
            />
            <div className="flex w-full gap-ui-2">
              <button
                type="button"
                disabled={disabled || busySlug === previewSticker.slug}
                onClick={() => void selectCatalogSticker(previewSticker)}
                className="min-h-control-touch flex-1 rounded-ui-md border-0 bg-primary px-ui-3 text-ui-label font-medium text-primary-foreground disabled:opacity-50"
              >
                {trUi('chat.stickerSend')}
              </button>
              <button
                type="button"
                aria-pressed={library.favorites.includes(previewSticker.slug)}
                aria-label={trUi('chat.stickerFavoriteItem', { name: resolveStickerLabel(previewSticker, locale) })}
                onClick={() => favorite(previewSticker.slug)}
                className="flex min-h-control-touch min-w-control-touch items-center justify-center rounded-ui-md border border-border bg-card text-muted-foreground aria-pressed:text-primary"
              >
                <Heart size={18} fill={library.favorites.includes(previewSticker.slug) ? 'currentColor' : 'none'} />
              </button>
            </div>
          </div>
        )}
        {tab === 'discover' && !onlineEnabled && <p role="status">{trUi('chat.stickerGiphyUnconfigured')}</p>}
        {needsRemote && !current && <p role="status">{trUi('chat.stickerLoading')}</p>}
        {current?.error && <div role="alert">{current.error} <button type="button" onClick={() => setRetry(value => value + 1)}>{trUi('chat.stickerRetry')}</button></div>}
        {shownCatalog.length > 0 && !previewSticker && <p className="mb-ui-1 text-ui-caption text-muted-foreground">{trUi('chat.stickerPreviewHint')}</p>}
        {shownCatalog.length > 0 && <div className={gridClass}>
          {shownCatalog.map(item => {
            const label = resolveStickerLabel(item, locale)
            const src = resolveStickerImage(item, memeCaptionVi)
            return <div key={item.slug} className="relative min-w-0">
              <button type="button" disabled={disabled || busySlug === item.slug} aria-label={label} title={label} className={itemClass}
                onContextMenu={event => { event.preventDefault(); setPreviewSticker(item) }}
                onKeyDown={event => { if (event.key === 'p' || event.key === 'P') { event.preventDefault(); setPreviewSticker(item) } else if (event.key === 'Escape') { setPreviewSticker(null) } }}
                onClick={event => { if (event.shiftKey) { setPreviewSticker(item); return } void selectCatalogSticker(item) }}>
                <img src={src} alt="" draggable={false} loading="lazy" decoding="async" className="size-full object-contain" />
              </button>
              {favoriteButton(item.slug, label)}
            </div>
          })}
        </div>}
        {online.length > 0 && <div className={gridClass}>
          {online.map(item => <div key={item.id} className="relative min-w-0">
            <button type="button" disabled={disabled} aria-label={item.title} title={item.title} className={itemClass}
              onClick={() => { remember(giphyPrefix + item.id); onSelectOnline?.(item.url) }}>
              <img src={item.preview} alt="" draggable={false} loading="lazy" decoding="async" referrerPolicy="no-referrer" className="size-full object-contain" />
            </button>
            {favoriteButton(giphyPrefix + item.id, item.title)}
          </div>)}
        </div>}
        {needsRemote && current && !current.error && <p className="text-ui-caption text-muted-foreground">Powered by GIPHY</p>}
        {tab === 'discover' && current && !current.error && <div className="flex justify-between gap-ui-1">
          <button type="button" disabled={offset === 0} onClick={() => setOffset(value => Math.max(0, value - 24))}>{trUi('chat.stickerPrevPage')}</button>
          <button type="button" disabled={current.nextOffset === null} onClick={() => { if (current.nextOffset !== null) setOffset(current.nextOffset) }}>{trUi('chat.stickerNextPage')}</button>
        </div>}
        {shownCatalog.length === 0 && !online.length && (!needsRemote || (current && !current.error)) && !(tab === 'discover' && !onlineEnabled) && <p role="status">{trUi('chat.noSticker')}</p>}
      </div>
    </>}
  </div>
}
