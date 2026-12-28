import { useState } from 'react'
import { Clock3, Heart, Layers, Plus, User } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { stickerPacks } from '../utils/stickerPacks'
import { usePickerLibrary } from '../hooks/usePickerLibrary'
import CreateStickerPanel from './CreateStickerPanel'
import PersonalStickerPanel from './PersonalStickerPanel'
import PackGrid from './PackGrid'

type Props = { request?: ApiRequest; onSelect: (file: File) => void; disabled: boolean; userId?: number }

const tabs = [
  ['recent', 'chat.packRecent', Clock3],
  ['favorites', 'chat.packFavorites', Heart],
  ['personal', 'chat.packMine', User],
  ['all', 'chat.packShelf', Layers],
] as const
type Tab = typeof tabs[number][0] | 'pack' | 'create'

export default function ChatStickerPicker(props: Props) {
  return <StickerShelf key={props.userId ?? 'guest'} {...props} />
}

function StickerShelf({ request, onSelect, disabled, userId }: Props) {
  const t = useUiTranslation()
  const { library, hearts, remember } = usePickerLibrary(userId, 'stickers')
  const [tab, setTab] = useState<Tab>('pack')
  const [pack, setPack] = useState(stickerPacks[0])
  const [query, setQuery] = useState('')
  const saved = tab === 'recent' || tab === 'favorites' ? library[tab] : undefined
  const button = 'flex h-10 min-w-0 flex-1 cursor-pointer items-center justify-center rounded-ui-md border-0 bg-transparent p-0 text-muted-foreground hover:bg-muted aria-pressed:bg-accent aria-pressed:text-primary'
  function show(next: Tab) {
    setTab(next)
    setQuery('')
  }
  const create = request && <button type="button" title={t('chat.packCreate')} aria-label={t('chat.packCreate')}
    onClick={() => show('create')} className="flex min-h-9 cursor-pointer items-center justify-center gap-ui-1 rounded-full border-0 bg-accent px-ui-2 text-ui-label text-primary">
    <Plus size={15} aria-hidden="true" />{t('chat.packCreate')}
  </button>

  return <div className="flex min-w-0 flex-col gap-ui-2 pt-ui-1 text-foreground">
    <div className="flex items-center gap-ui-1" role="group" aria-label={t('chat.packShelf')}>
      {tabs.map(([id, key, Icon]) =>
        <button key={id} type="button" title={t(key)} aria-label={t(key)} aria-pressed={tab === id}
          onClick={() => show(id)} className={button}><Icon size={18} aria-hidden="true" /></button>)}
      <span className="h-6 w-px bg-border" aria-hidden="true" />
      {stickerPacks.map(value => <button key={value.id} type="button"
        aria-pressed={tab === 'pack' && pack.id === value.id && !query.trim()}
        aria-label={t(value.label)} title={t(value.label)} onClick={() => { setPack(value); show('pack') }}
        className={button + ' aria-pressed:ring-2 aria-pressed:ring-inset aria-pressed:ring-primary'}>
        <img alt="" src={value.items[0].src} className="size-9 max-w-full object-contain" draggable={false} />
      </button>)}
    </div>
    {tab === 'create' ? (request && <CreateStickerPanel userId={userId} request={request} disabled={disabled} onSelect={onSelect} />)
      : <>
        {tab !== 'pack' && <div className="flex items-center justify-between gap-ui-1">
          <strong className="text-ui-label">{t(tabs.find(([id]) => id === tab)?.[1] ?? 'chat.packShelf')}</strong>
          {create}
        </div>}
        {tab === 'personal' ? <PersonalStickerPanel userId={userId} disabled={disabled} onSelect={onSelect} />
          : <>
            <div className="flex gap-ui-1">
              <input type="search" aria-label={t('chat.stickerSearch')} placeholder={t('chat.stickerPlaceholder')}
                value={query} maxLength={50} onChange={event => setQuery(event.target.value)}
                className="min-h-10 min-w-0 flex-1 rounded-full border-0 bg-muted px-ui-3 text-ui-label text-foreground" />
              {tab === 'pack' && create}
            </div>
            <div key={tab + pack.id} className="max-h-60 overflow-y-auto overscroll-contain px-ui-1">
              {saved?.length === 0 ? <p role="status" className="text-center text-ui-label text-muted-foreground">
                {t(tab === 'recent' ? 'chat.packRecentEmpty' : 'chat.packFavoriteEmpty')}
              </p> : <PackGrid packs={tab !== 'pack' || query.trim() ? stickerPacks : [pack]} saved={saved} hearts={hearts}
                disabled={disabled} query={query} onSelect={(file, id) => { remember(id); onSelect(file) }} />}
            </div>
          </>}
      </>}
  </div>
}
