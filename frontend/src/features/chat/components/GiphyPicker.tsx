import { useEffect, useState } from 'react'
import { Clock3, Heart } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { getGiphyByIds, giphyConfigured, searchGiphyPage, type GiphyPage } from '../api/giphy'
import { usePickerLibrary } from '../hooks/usePickerLibrary'
import { gifPack, matchesSearch } from '../utils/stickerPacks'
import ChatMediaTile from './ChatMediaTile'
import PackGrid from './PackGrid'

type Props = {
  disabled: boolean
  userId?: number
  onSelect: (url: string) => void
  onFile?: (file: File) => void
}

const topics = [
  ['', 'chat.packTrending'], ['funny', 'chat.packLaugh'], ['love', 'chat.packLove'],
  ['cute pets', 'chat.packPets'], ['dance', 'chat.packDance'], ['anime', 'chat.packAnime'],
  ['party', 'chat.packParty'], ['travel', 'chat.packTravel'], ['sad', 'chat.packCry'],
  ['meme', 'chat.packMeme'], ['hello', 'chat.packHello'], ['surprised', 'chat.packWow'],
] as const
const savedTabs = [['recent', 'chat.packRecent', Clock3], ['favorites', 'chat.packFavorites', Heart]] as const

export default function GiphyPicker({ disabled, userId, onSelect, onFile }: Props) {
  const t = useUiTranslation()
  const { library, hearts, remember } = usePickerLibrary(userId, 'gifs')
  const [topic, setTopic] = useState(giphyConfigured ? '' : 'sovo')
  const [query, setQuery] = useState('')
  const [retry, setRetry] = useState(0)
  const [pages, setPages] = useState<number[]>([0])
  const [result, setResult] = useState<(GiphyPage & { key: string; failed?: boolean })>()
  const saved = topic === 'recent' || topic === 'favorites' ? library[topic] : undefined
  const savedIds = saved?.filter(id => id.startsWith('giphy-')).map(id => id.slice(6)).join(',')
  const local = topic === 'sovo' || saved?.some(id => id.startsWith('loops-'))
  const offset = pages[pages.length - 1]
  const search = saved ? '' : query.trim() || topic
  const key = JSON.stringify([search, savedIds, offset, retry])
  const current = result?.key === key ? result : undefined
  const remote = saved ? Boolean(savedIds) : topic !== 'sovo'
  useEffect(() => {
    if (!remote || !giphyConfigured) return
    const controller = new AbortController()
    const timer = window.setTimeout(() => {
      const request = savedIds
        ? getGiphyByIds(savedIds.split(','), controller.signal).then(items => ({ items, nextOffset: null }))
        : searchGiphyPage('gifs', search, controller.signal, offset)
      void request.then(page => {
        if (!controller.signal.aborted) setResult({ key, ...page })
      }, () => {
        if (!controller.signal.aborted) setResult({ key, items: [], nextOffset: null, failed: true })
      })
    }, savedIds ? 0 : 300)
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [remote, search, offset, key, savedIds])

  function selectTopic(value: string) {
    setTopic(value)
    setQuery('')
    setPages([0])
  }

  const chip = 'flex min-h-9 shrink-0 cursor-pointer items-center justify-center rounded-full border-0 bg-muted px-ui-3 text-ui-label text-foreground hover:bg-accent aria-pressed:bg-primary aria-pressed:text-primary-foreground disabled:opacity-50'
  const items = current?.items.filter(item => !saved || matchesSearch(item.title, query))
  const next = current?.nextOffset
  const showLocal = local && onFile
  return <div className="flex min-w-0 flex-col gap-ui-2 pt-ui-1">
    <div className="flex items-center gap-ui-1">
      <input type="search" aria-label={t('chat.packSearchGif')} placeholder={t('chat.packSearchGif')} value={query} maxLength={50}
        onChange={event => { setQuery(event.target.value); setPages([0]) }}
        className="min-h-10 min-w-0 flex-1 rounded-full border-0 bg-muted px-ui-3 text-ui-label text-foreground" />
      {savedTabs.map(([id, label, Icon]) => <button key={id} type="button" className={chip} title={t(label)}
        aria-label={t(label)} aria-pressed={topic === id}
        onClick={() => selectTopic(topic === id ? (giphyConfigured ? '' : 'sovo') : id)}>
        <Icon size={17} aria-hidden="true" />
      </button>)}
    </div>
    {giphyConfigured && <div role="group" aria-label={t('common.ui.giphyType')} className="flex gap-ui-1 overflow-x-auto overscroll-contain pb-ui-1">
      {onFile && <button type="button" className={chip} aria-pressed={topic === 'sovo'} onClick={() => selectTopic('sovo')}>Sovo</button>}
      {topics.map(([id, label]) => <button type="button" key={id} className={chip} aria-pressed={!query && topic === id}
        onClick={() => selectTopic(id)}>{t(label)}</button>)}
    </div>}
    <div key={topic + ':' + offset} className="max-h-60 overflow-y-auto overscroll-contain">
      {saved && <strong className="mb-ui-1 block text-ui-label">{t(topic === 'recent' ? 'chat.packRecent' : 'chat.packFavorites')}</strong>}
      {saved?.length === 0 && <p role="status" className="text-center text-ui-label text-muted-foreground">
        {t(topic === 'recent' ? 'chat.gifRecentEmpty' : 'chat.gifFavoriteEmpty')}
      </p>}
      {showLocal && <PackGrid packs={[gifPack]} gif disabled={disabled} query={query} hearts={hearts} saved={saved}
        hideEmpty={remote && Boolean(items?.length)} onSelect={(file, id) => { remember(id); showLocal(file) }} />}
      {remote && (!giphyConfigured ? <p role="status">{t('chat.gifUnavailable')}</p>
        : !current ? <p role="status">{t('common.loadingDots')}</p>
        : current.failed ? <div role="alert">{t('chat.packLoadFailed')} <button type="button" onClick={() => setRetry(value => value + 1)}>{t('common.retry')}</button></div>
        : <>
          {!items?.length && !showLocal && <p role="status">{t('chat.packNoGif')}</p>}
          <div className="grid grid-cols-2 gap-ui-2">
            {items?.map(item => <ChatMediaTile key={item.id} id={'giphy-' + item.id} hearts={hearts}
              label={item.title} src={item.preview} gif disabled={disabled}
              onSend={() => { remember('giphy-' + item.id); onSelect(item.url) }} />)}
          </div>
          {!saved && (offset > 0 || next != null) && <div className="mt-ui-2 flex justify-between gap-ui-1">
            <button type="button" className={chip} disabled={!offset} onClick={() => setPages(prev => prev.slice(0, -1))}>{t('chat.stickerPrevPage')}</button>
            <button type="button" className={chip} disabled={next == null} onClick={() => { if (next != null) setPages(prev => [...prev, next]) }}>{t('chat.stickerNextPage')}</button>
          </div>}
        </>)}
    </div>
    {remote && giphyConfigured && <span className="text-ui-caption text-muted-foreground">Powered by GIPHY</span>}
  </div>
}
