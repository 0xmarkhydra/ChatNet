import { communityPath } from '@/shared/utils/communityPath'
import { useEffect, useRef, useState, type Dispatch, type ReactNode, type SetStateAction } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { ArrowLeft, Check, ChevronDown, Flag, Globe, Link2, LockKeyhole, MessageCircle, ScrollText, Settings, UsersRound } from 'lucide-react'
import { useApi } from '@/shared/context/ApiContext'
import { useSession } from '@/shared/context/SessionContext'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import UserAvatar from '@/shared/ui/UserAvatar'
import landscape from '@/shared/assets/travel/p4.webp'
import { joinPublicGroup, loadCommunityBoard, removeGroupMember } from '../../chat'
import { listBoardPosts, reportCommunity } from '../api/posts'
import { useCommunityPage, type Board } from '../hooks/useCommunityPage'
import type { Post } from '../types'
import CommunityEditor from './CommunityEditor'
import CommunityComposer, { type BoardUpload } from './CommunityComposer'

export type { BoardUpload }
type Props = {
  id: number
  posts: Post[]
  setPosts: Dispatch<SetStateAction<Post[]>>
  onOpenChat: (id: number) => void
  render: (posts: Post[]) => ReactNode
  upload: BoardUpload
  uploading: boolean
}
const icon = 'grid size-10 shrink-0 place-items-center rounded-full border border-border bg-card hover:bg-muted'
const pill = 'inline-flex min-h-10 items-center justify-center gap-1.5 rounded-full border border-border px-3 text-sm font-semibold hover:bg-muted'

export default function CommunityBoard(props: Props) {
  const { id, setPosts } = props
  const { apiFetch } = useApi()
  const request = useLatest(apiFetch)
  const { session } = useSession()
  const t = useUiTranslation()
  const navigate = useNavigate()
  const [params] = useSearchParams()
  const directory = communityPath(undefined, params.get('scope') === 'joined')
  const [board, setBoard] = useState<Board | null>(null)
  const [failed, setFailed] = useState(false)
  const [revision, setRevision] = useState(0)
  const [panel, setPanel] = useState<'edit' | 'report' | 'leave' | null>(null)
  const [busy, setBusy] = useState(false)
  const [notice, setNotice] = useState<'ok' | 'copied' | 'error' | 'pending' | null>(null)
  const [oldest, setOldest] = useState(false)
  const [generation, setGeneration] = useState(0)
  const container = useRef<HTMLElement>(null)
  const lock = useRef(false)

  useEffect(() => {
    const controller = new AbortController()
    void loadCommunityBoard(request.current, id, controller.signal).then(async response => {
      if (!response.ok) throw new Error()
      const data = await response.json() as Board
      if (data.id !== id) throw new Error()
      if (!controller.signal.aborted) { setFailed(false); setBoard(data) }
    }).catch(() => { if (!controller.signal.aborted) { setBoard(null); setFailed(true) } })
    return () => controller.abort()
  }, [id, request, revision])

  function reload() {
    setFailed(false)
    setPanel(null)
    setBoard(null)
    setPosts([])
    setRevision(value => value + 1)
  }

  async function action(kind: 'join' | 'leave' | 'copy' | 'report', reason = '') {
    if (lock.current) return
    lock.current = true
    setBusy(true)
    setNotice(null)
    try {
      if (kind === 'copy') {
        await navigator.clipboard.writeText(new URL(communityPath(id), window.location.origin).href)
        setNotice('copied')
        return
      }
      const response = await (kind === 'join' ? joinPublicGroup(apiFetch, id)
        : kind === 'leave' ? removeGroupMember(apiFetch, id, session.user.id)
        : reportCommunity(apiFetch, id, reason))
      if (!response.ok) throw new Error()
      if (!container.current) return
      if (kind === 'leave') {
        setPosts([])
        navigate(directory, { replace: true })
      } else if (kind === 'join') {
        const result = await response.json()
        if (result.status === 'pending') setNotice('pending')
        else if (result.status !== 'member') throw new Error()
        if (container.current) reload()
      } else {
        setNotice('ok')
        setPanel(null)
      }
    } catch { setNotice('error') }
    finally { lock.current = false; setBusy(false) }
  }

  const tags = [...new Set(board?.topic.split(/[,;#·，、\n]+/).map(tag => tag.trim()).filter(Boolean))]
  const member = Boolean(board?.role)
  return <section ref={container} className="min-w-0 text-foreground">
    <div className="relative h-32 bg-primary/10 sm:h-40">
      <img src={landscape} className="size-full object-cover" alt="" />
      <Link to={directory} className="absolute top-3 left-3 inline-flex min-h-10 items-center gap-2 rounded-full bg-card/95 px-3 text-sm font-semibold shadow-ui-sm">
        <ArrowLeft size={17} />{t('feed.community')}
      </Link>
    </div>
    {!board ? <div className="p-6 text-center text-muted-foreground" role="status">
      {failed ? <><p>{t('feed.boardUnavailable')}</p><button className={pill + ' mt-3'} onClick={reload}>{t('common.retry')}</button></> : t('common.loading')}
    </div> : <>
      <header className="px-4 pb-4 sm:px-5">
        <div className="flex flex-wrap items-end justify-between gap-2">
          <div className="relative -mt-9 rounded-full border-4 border-card bg-card">
            <UserAvatar name={board.name} imageUrl={board.avatarUrl} group className="size-20 text-2xl" />
          </div>
          <div className="flex flex-wrap items-center gap-2 pt-3">
            {member ? <>
              {board.role === 'owner' ? <span className="inline-flex items-center gap-1 text-sm font-semibold text-primary"><Check size={16} />{t('discover.joined')}</span>
                : <button className={pill} aria-expanded={panel === 'leave'} onClick={() => setPanel(panel === 'leave' ? null : 'leave')}><Check size={15} />{t('discover.joined')}<ChevronDown size={14} /></button>}
              <button className={icon} aria-label={t('feed.communityChat')} title={t('feed.communityChat')} onClick={() => props.onOpenChat(id)}><MessageCircle size={18} /></button>
              {board.canEdit && <button className={icon} aria-label={t('common.editInfo')} title={t('common.editInfo')} aria-expanded={panel === 'edit'} onClick={() => setPanel(panel === 'edit' ? null : 'edit')}><Settings size={18} /></button>}
            </> : <button className="min-h-10 rounded-full bg-primary px-4 text-sm font-semibold text-primary-foreground" disabled={busy || board.pending} onClick={() => void action('join')}>{t(board.pending ? 'discover.joinPending' : 'discover.join')}</button>}
            <button className={icon} aria-label={t('feed.copyLink')} title={t('feed.copyLink')} onClick={() => void action('copy')}><Link2 size={18} /></button>
            <button className={icon} aria-label={t('common.report')} title={t('common.report')} aria-expanded={panel === 'report'} onClick={() => setPanel(panel === 'report' ? null : 'report')}><Flag size={17} /></button>
          </div>
        </div>
        <h2 className="mt-3 text-2xl font-bold tracking-tight wrap-anywhere">{board.name}</h2>
        <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-muted-foreground">
          {board.visibility === 'public' ? <Globe size={16} /> : <LockKeyhole size={16} />}
          {t(board.visibility === 'public' ? 'common.public' : 'common.private')}
          <UsersRound className="ml-2" size={16} />{t('common.countMembers', { count: board.memberCount })}
        </div>
        {!!tags.length && <div className="mt-3 flex flex-wrap gap-2">
          {tags.map(tag => <span key={tag} className="rounded-full bg-primary/10 px-3 py-1 text-xs font-semibold wrap-anywhere text-primary">#{tag}</span>)}
        </div>}
        {board.description && <p className="mt-3 text-sm leading-relaxed whitespace-pre-wrap wrap-anywhere">{board.description}</p>}
        {notice && <p role="status" className="mt-3 text-sm font-medium text-primary">{t(notice === 'copied' ? 'notifications.system.linkCopied' : notice === 'pending' ? 'discover.joinPending' : notice === 'ok' ? 'notifications.system.reportThanks' : 'notifications.system.actionFailed')}</p>}
      </header>
      {panel === 'edit' && board.canEdit && <CommunityEditor board={board} onSave={() => { setNotice(null); setPanel(null); setRevision(value => value + 1) }} onClose={() => setPanel(null)} />}
      {panel === 'leave' && <div className="border-t border-border-subtle p-4 text-sm">
        <p>{t('feed.boardLeave')}</p>
        <button className={pill + ' mt-3 text-destructive'} disabled={busy} onClick={() => void action('leave')}>{t('chat.leaveGroup')}</button>
        <button className="ml-3 px-2" onClick={() => setPanel(null)}>{t('common.cancel')}</button>
      </div>}
      {panel === 'report' && <form className="border-t border-border-subtle p-4 text-sm" onSubmit={event => {
        event.preventDefault()
        const reason = String(new FormData(event.currentTarget).get('reason')).trim()
        if (Array.from(reason).length >= 5) void action('report', reason)
        else setNotice('error')
      }}>
        <label>{t('feed.boardReason')}<textarea name="reason" className="mt-2 w-full rounded-xl border border-border bg-card p-3" required minLength={5} maxLength={500} /></label>
        <button disabled={busy} className={pill + ' mt-2'}>{t('feed.sendReport')}</button>
        <button type="button" className="ml-3 px-2" onClick={() => setPanel(null)}>{t('common.cancel')}</button>
      </form>}
      {!member ? <p className="border-t border-border-subtle p-6 text-center text-sm text-muted-foreground">{t('feed.boardGate')}{board.pending && <button type="button" className="ml-2 min-h-10 text-primary" onClick={reload}>{t('common.refresh')}</button>}</p> : <>
        <details key={board.rules} className="group border-y border-border-subtle px-4">
          <summary className="flex min-h-12 cursor-pointer list-none items-center gap-2 text-sm font-semibold">
            <ScrollText size={17} />{t('chat.communityRules')}<ChevronDown size={16} className="ml-auto group-open:rotate-180" />
          </summary>
          <p className="pb-4 text-sm leading-relaxed whitespace-pre-wrap wrap-anywhere">{board.rules || t('feed.boardNoRules')}</p>
        </details>
        <CommunityComposer board={board} upload={props.upload} uploading={props.uploading} onPublished={post => {
          setOldest(false)
          setPosts([post])
          setGeneration(value => value + 1)
        }} />
        <div className="flex items-center justify-between border-b border-border-subtle px-4 py-2 text-sm">
          <select aria-label={t('feed.feedFilter')} value={oldest ? 'oldest' : 'newest'} className="min-h-10 bg-card font-semibold"
            onChange={e => { setPosts([]); setOldest(e.target.value === 'oldest') }}>
            <option value="newest">{t('common.newest')}</option><option value="oldest">{t('feed.oldest')}</option>
          </select>
          <button className="min-h-10 text-muted-foreground hover:text-primary" onClick={() => setGeneration(value => value + 1)}>{t('common.refresh')}</button>
        </div>
        <BoardPosts key={String(oldest) + generation} {...props} oldest={oldest} />
      </>}
    </>}
  </section>
}

function BoardPosts({ id, posts, setPosts, render, oldest }: Props & { oldest: boolean }) {
  const { apiFetch } = useApi()
  const t = useUiTranslation()
  const { status, fetchPage } = useCommunityPage((before, signal) => listBoardPosts(apiFetch, id, oldest, before, signal), setPosts, 15, 0, oldest ? 'asc' : 'desc')
  const visible = posts.filter(post => post.communityId === id)
  return <>
    {render(visible)}
    {status === 'done' && !visible.length && <p className="p-6 text-center text-sm text-muted-foreground">{t('feed.communityEmpty')}</p>}
    {status !== 'done' && <button type="button" className="w-full py-4 text-sm font-semibold text-primary" disabled={status === 'loading'} onClick={fetchPage}>
      {status === 'error' && t('feed.communityLoadError') + ' '}{t(status === 'loading' ? 'common.loading' : status === 'error' ? 'common.retry' : 'feed.communityLoadMore')}
    </button>}
  </>
}
