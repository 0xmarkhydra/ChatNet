import { communityPath } from '@/shared/utils/communityPath'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useState, type ReactNode } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { ChevronRight, Globe, LockKeyhole, MessageCircle, Plus, Search } from 'lucide-react'
import { useApi } from '@/shared/context/ApiContext'
import { listCommunityBoards, type Conversation } from '../../chat'
import UserAvatar from '@/shared/ui/UserAvatar'
import { type Board, useCommunityPage } from '../hooks/useCommunityPage'
import CommunityEditor from './CommunityEditor'

type Props = { groups: Conversation[]; search: string; onOpen: (id: number) => void }

export default function FeedCommunitiesList({ groups, search, onOpen, children }: Props & { children: ReactNode }) {
  const t = useUiTranslation()
  const navigate = useNavigate()
  const [params, setParams] = useSearchParams()
  const scope = params.get('scope') === 'joined' ? 'joined' : 'public'
  function setScope(next: 'joined' | 'public') {
    if (scope === next) return
    const query = new URLSearchParams(params)
    if (next === 'joined') query.set('scope', 'joined')
    else query.delete('scope')
    setParams(query)
  }
  const [query, setQuery] = useState('')
  const [creating, setCreating] = useState(false)
  const value = (search || query).trim().slice(0, 100)
  return <section className="grid min-w-0 grid-cols-1 gap-4" aria-label={t('common.ui.communityList')}>
    <div className="min-w-0 rounded-2xl border border-border-subtle bg-card">
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 pt-4">
        <h2 className="text-xl font-bold">{t('feed.community')}</h2>
        <button aria-expanded={creating} type="button" onClick={() => setCreating(!creating)} className="inline-flex min-h-10 items-center gap-1 rounded-full bg-primary px-4 text-sm font-semibold text-primary-foreground">
          <Plus size={17} />{t('chat.communityCreate')}
        </button>
      </div>
      {creating && <CommunityEditor onClose={() => setCreating(false)} onSave={id => navigate(communityPath(id, true))} />}
      {!search && <label className="mx-4 mt-4 flex items-center gap-2 rounded-xl bg-muted px-3 py-3 text-muted-foreground">
        <Search size={18} aria-hidden="true" />
        <input type="search" value={query} maxLength={100} onChange={event => setQuery(event.target.value)}
          className="min-w-0 flex-1 bg-transparent text-sm text-foreground" placeholder={t('common.ui.findCommunityPlaceholder')} aria-label={t('common.ui.findCommunity')} />
      </label>}
      <div className="mt-2 flex border-b border-border-subtle px-4">
        {(['public', 'joined'] as const).map(key => <button key={key} type="button" aria-pressed={scope === key} onClick={() => setScope(key)}
          className="min-h-12 flex-1 border-b-2 border-transparent text-sm font-semibold text-muted-foreground aria-pressed:border-primary aria-pressed:text-primary">
          {t(key === 'joined' ? 'feed.yourCommunities' : 'feed.boardExplore')}
        </button>)}
      </div>
    </div>
    {scope === 'public' && !value ? children : <Results key={scope + ':' + value} groups={groups} search={value} scope={scope} onOpen={onOpen} />}
  </section>
}

function Results({ groups, search, scope, onOpen }: Props & { scope: 'joined' | 'public' }) {
  const t = useUiTranslation()
  const { apiFetch } = useApi()
  const [items, setItems] = useState<Board[]>([])
  const { status, fetchPage } = useCommunityPage((before, signal) => listCommunityBoards(apiFetch, scope, search, before, signal), setItems, 20, search ? 250 : 0)
  return <div className="min-w-0 divide-y divide-border-subtle rounded-2xl border border-border-subtle bg-card">
    {items.map(group => <article key={group.id} className="flex items-center gap-3 p-4 hover:bg-muted/40">
      <Link to={communityPath(group.id, scope === 'joined')} className="flex min-w-0 flex-1 items-center gap-3" aria-label={t('common.ui.openCommunityNamed', { v1: group.name })}>
        <UserAvatar name={group.name} size="lg" imageUrl={groups.find(item => item.id === group.id)?.avatarUrl} group />
        <div className="min-w-0 flex-1">
          <h3 className="truncate font-semibold">{group.name}</h3>
          <p className="mt-1 flex flex-wrap items-center gap-1 text-xs text-muted-foreground">
            {group.visibility === 'public' ? <Globe size={13} /> : <LockKeyhole size={13} />}
            {t(group.visibility === 'public' ? 'common.public' : 'common.private')} · {t('common.countMembers', { count: group.memberCount })}
          </p>
          {group.description && <p className="mt-1 line-clamp-2 wrap-anywhere text-sm text-muted-foreground">{group.description}</p>}
          {group.pending && !group.role && <small className="text-primary">{t('discover.joinPending')}</small>}
        </div>
        <ChevronRight size={17} className="shrink-0 text-muted-foreground" />
      </Link>
      {group.role && <button type="button" className="grid size-10 shrink-0 place-items-center rounded-full bg-primary/10 text-primary" onClick={() => onOpen(group.id)} aria-label={t('common.ui.openConversationNamed', { v1: group.name })}><MessageCircle size={18} /></button>}
    </article>)}
    {status === 'done' && !items.length && <p className="p-8 text-center text-sm text-muted-foreground">{t(search ? 'common.noMatchingResults' : scope === 'joined' ? 'discover.noCommunities' : 'discover.noMatchingCommunities')}</p>}
    {status !== 'done' && <button className="w-full p-4 text-sm font-semibold text-primary" type="button" disabled={status === 'loading'} onClick={fetchPage}>
      {t(status === 'loading' ? 'common.loading' : status === 'error' ? 'common.retry' : 'feed.communityLoadMore')}
    </button>}
  </div>
}