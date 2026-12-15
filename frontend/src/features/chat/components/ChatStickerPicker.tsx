import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useState } from 'react'
import { Heart } from 'lucide-react'
import { getGiphyByIds, giphyConfigured, searchGiphyPage, type GiphyItem } from '../api/giphy'
import type { ApiRequest } from '@/shared/types/api'
import CreateStickerPanel from './CreateStickerPanel'
import PersonalStickerPanel from './PersonalStickerPanel'

type Props = { request?: ApiRequest; onSelect: (file: File) => void; onSelectOnline?: (url: string) => void; disabled: boolean; userId?: number }
type Library = { recent: string[]; favorites: string[] }
type Tab = 'discover' | 'create' | 'recent' | 'favorites' | 'personal'
const prefix = 'giphy-'
const validId = (id: unknown): id is string => typeof id === 'string' && /^giphy-[A-Za-z0-9_-]{1,80}$/.test(id)

function readLibrary(key: string): Library {
  try {
    const value = JSON.parse(localStorage.getItem(key) || '{}') as Partial<Library>
    const ids = (items: unknown, max: number) => Array.isArray(items) ? [...new Set(items.filter(validId))].slice(0, max) : []
    return { recent: ids(value.recent, 30), favorites: ids(value.favorites, 100) }
  } catch { return { recent: [], favorites: [] } }
}

export default function ChatStickerPicker({ request, onSelect, onSelectOnline, disabled, userId }: Props) {
  const trUi = useUiTranslation()
  const onlineEnabled = giphyConfigured && Boolean(onSelectOnline)
  const storageKey = 'soco.stickers.' + (userId ?? 'guest')
  const [library, setLibrary] = useState(() => readLibrary(storageKey))
  const [tab, setTab] = useState<Tab>('discover')
  const [rendition, setRendition] = useState<'still' | 'animated'>('still')
  const [query, setQuery] = useState('')
  const [offset, setOffset] = useState(0)
  const [retry, setRetry] = useState(0)
  const [remote, setRemote] = useState<{ key: string; items: GiphyItem[]; nextOffset: number | null; error?: string }>()

  const saved = tab === 'recent' || tab === 'favorites' ? library[tab] : []
  const savedIds = saved.filter(id => id.startsWith(prefix)).map(id => id.slice(prefix.length)).join(',')
  const remoteKey = JSON.stringify([tab, query, offset, retry, savedIds])
  const needsRemote = onlineEnabled && (tab === 'discover' || ((tab === 'recent' || tab === 'favorites') && savedIds !== ''))
  const current = needsRemote && remote?.key === remoteKey ? remote : undefined
  useEffect(() => {
    if (!needsRemote) return
    const controller = new AbortController()
    const timer = window.setTimeout(() => {
      const request = tab === 'discover'
        ? searchGiphyPage('stickers', query, controller.signal, offset)
        : getGiphyByIds(savedIds.split(','), controller.signal).then(items => ({ items, nextOffset: null }))
      void request.then(result => {
        if (!controller.signal.aborted) setRemote({ key: remoteKey, ...result })
      }, (reason: unknown) => {
        if (!controller.signal.aborted) setRemote({ key: remoteKey, items: [], nextOffset: null, error: reason instanceof Error ? reason.message : 'Không tải được sticker.' })
      })
    }, tab === 'discover' ? 300 : 0)
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [needsRemote, tab, query, offset, savedIds, remoteKey])

  function save(next: Library) {
    setLibrary(next)
    try { localStorage.setItem(storageKey, JSON.stringify(next)) } catch { /* Storage unavailable. */ }
  }
  function favorite(id: string) {
    save({ ...library, favorites: library.favorites.includes(id) ? library.favorites.filter(value => value !== id) : [id, ...library.favorites].slice(0, 100) })
  }
  function remember(id: string) {
    save({ ...library, recent: [id, ...library.recent.filter(value => value !== id)].slice(0, 30) })
  }
  function changeTab(next: Tab) { setTab(next); setOffset(0); setQuery('') }
  const online = (current?.items ?? []).flatMap(item => rendition === 'animated' ? [item] : item.stillUrl && item.stillPreview ? [{ ...item, url: item.stillUrl, preview: item.stillPreview }] : [])
  const favoriteButton = (id: string, label: string) => <button type="button" disabled={disabled} aria-label={'Yêu thích ' + label}
    aria-pressed={library.favorites.includes(id)} onClick={() => favorite(id)}
    className="absolute right-0 top-0 flex size-7 items-center justify-center rounded-ui-sm border-0 bg-card text-muted-foreground aria-pressed:text-primary">
    <Heart size={14} fill={library.favorites.includes(id) ? 'currentColor' : 'none'} />
  </button>
  const gridClass = 'grid grid-cols-4 content-start gap-ui-2'
  const itemClass = 'flex aspect-square w-full min-h-control-touch cursor-pointer items-center justify-center rounded-ui-md border-0 bg-transparent p-ui-1 hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50'

  return <div className="flex min-h-0 flex-1 flex-col gap-ui-2 p-ui-2">
    <div className="flex shrink-0 flex-wrap gap-ui-1" role="group" aria-label={trUi("chat.selectSticker")}>
      {([['discover', 'Khám phá'], ['recent', 'Gần đây'], ['favorites', 'Yêu thích'], ['personal', 'Của tôi'], ['create', 'Tạo mới']] as const).map(([id, label]) =>
        <button type="button" key={id} aria-pressed={tab === id} onClick={() => changeTab(id)}
          className="min-h-control-touch flex-1 rounded-ui-md border-0 bg-transparent text-ui-label text-foreground aria-pressed:bg-accent aria-pressed:text-primary">{label}</button>)}
    </div>
    {tab === 'create' ? (request ? <CreateStickerPanel userId={userId} request={request} disabled={disabled} onSelect={onSelect} /> : <p role="status">{trUi('chat.stickerAiUnavailable')}</p>) : tab === 'personal' ? <PersonalStickerPanel key={userId ?? 'guest'} userId={userId} disabled={disabled} onSelect={onSelect} /> : <>
    <div className="flex shrink-0 gap-ui-1" role="group" aria-label={trUi('chat.stickerType')}>
      {([['still', 'Sticker tĩnh'], ['animated', 'Sticker động']] as const).map(([id, label]) => <button key={id} type="button" aria-pressed={rendition === id} onClick={() => setRendition(id)} className="min-h-control-touch flex-1 rounded-ui-md border-0 bg-transparent text-ui-label aria-pressed:bg-accent">{label}</button>)}
    </div>
    <div className="flex shrink-0 gap-ui-1">
      <input type="search" aria-label={trUi("chat.stickerSearch")} placeholder={trUi("chat.stickerPlaceholder")} value={query} maxLength={50}
        onChange={event => { setQuery(event.target.value); setOffset(0) }}
        className="min-h-control-touch min-w-0 flex-1 rounded-ui-md border border-border bg-card px-ui-3 text-foreground" />
    </div>
    <div className="min-h-0 max-h-64 flex-1 overflow-y-auto overscroll-contain">
      {tab === 'discover' && !onlineEnabled && <p role="status">{trUi('chat.stickerGiphyUnconfigured')}</p>}
      {needsRemote && !current && <p role="status">{trUi('chat.stickerLoading')}</p>}
      {current?.error && <div role="alert">{current.error} <button type="button" onClick={() => setRetry(value => value + 1)}>{trUi('chat.stickerRetry')}</button></div>}
      {online.length > 0 && <div className={gridClass}>
        {online.map(item => <div key={item.id} className="relative min-w-0">
          <button type="button" disabled={disabled} aria-label={item.title} title={item.title} className={itemClass}
            onClick={() => { remember(prefix + item.id); onSelectOnline?.(item.url) }}>
            <img src={item.preview} alt="" draggable={false} loading="lazy" decoding="async" referrerPolicy="no-referrer" className="size-full object-contain" />
          </button>
          {favoriteButton(prefix + item.id, item.title)}
        </div>)}
      </div>}
      {needsRemote && current && !current.error && <p className="text-ui-caption text-muted-foreground">Powered by GIPHY</p>}
      {tab === 'discover' && current && !current.error && <div className="flex justify-between gap-ui-1">
        <button type="button" disabled={offset === 0} onClick={() => setOffset(value => Math.max(0, value - 24))}>{trUi('chat.stickerPrevPage')}</button>
        <button type="button" disabled={current.nextOffset === null} onClick={() => { if (current.nextOffset !== null) setOffset(current.nextOffset) }}>{trUi('chat.stickerNextPage')}</button>
      </div>}
      {!online.length && (!needsRemote || (current && !current.error)) && !(tab === 'discover' && !onlineEnabled) && <p role="status">{trUi("chat.noSticker")}</p>}
    </div>
    </>}
  </div>
}