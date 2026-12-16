import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { Flag, PencilLine } from 'lucide-react'
import type { Place } from '@/shared/api/places'
import { useLatest } from '@/shared/hooks/useLatest'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { parsePostExtras } from '../../feed'

type Preview = {id:number; author:string; authorDisplayName:string; placeName:string; content:string; topics:string[]; createdAt:string}
type Props = {request:ApiRequest; place:Place}
const filters = ['experience','food','stay','scenery','qa'] as const
const button = 'inline-flex min-h-control-touch items-center justify-center gap-1 rounded-xl bg-secondary px-3 text-sm font-medium text-primary hover:underline disabled:opacity-60'

function Contribution({request,place,post}:Props & {post?:Preview}) {
  const t = useUiTranslation()
  const [note, setNote] = useState('')
  const [open,setOpen] = useState(false)
  const [state,setState] = useState<'busy'|'done'|'failed'|'idle'>('idle')
  const busy = state === 'busy'
  async function submit() {
    if (busy) return
    setState('busy')
    try {
      const body = post ? {targetType:'post',targetId:post.id,reason:'Unrelated place: ' + place.id} : {note:note.trim()}
      const path = post ? '/api/feed/reports' : '/api/feed/places/' + encodeURIComponent(place.id) + '/feedback'
      const response = await request(path,{method:post?'POST':'PUT',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)})
      setState(response.ok ? 'done' : 'failed')
    } catch { setState('failed') }
  }
  if (state === 'done') return <small role="status">{t('discover.placeSent')}</small>
  return <div className="grid gap-2">
    <button type="button" aria-expanded={open} className="inline-flex min-h-9 items-center gap-1 justify-self-start text-xs text-muted-foreground hover:text-primary" onClick={() => setOpen(!open)}>
      {post ? <Flag size={14}/> : <PencilLine size={14}/>}{t(post?'discover.unrelated':'discover.placeFeedback')}
    </button>
    {open && <form className="flex flex-wrap gap-2" onSubmit={event => {event.preventDefault(); void submit()}}>
      {!post && <input required minLength={5} maxLength={500} className="min-h-control-touch min-w-0 flex-1 rounded-xl bg-muted px-3" disabled={busy}
        aria-label={t('discover.placeNote')} placeholder={t('discover.placeNote')} value={note} onChange={e => setNote(e.target.value)}/>}
      <button type="submit" className={button} disabled={busy || (!post && Array.from(note.trim()).length < 5)}>{t(post?'discover.unrelated':'discover.sendPlace')}</button>
      <button type="button" className={button} disabled={busy} onClick={() => setOpen(false)}>{t('common.cancel')}</button>
      {state === 'failed' && <span role="alert">{t('discover.placeFailure')}</span>}
    </form>}
  </div>
}

function PublicPosts({request,place,kind}:Props & {kind:string}) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const api = useLatest(request)
  const [posts,setPosts] = useState<Preview[]>([])
  const [before,setBefore] = useState(0)
  const [retry,setRetry] = useState(0)
  const [status,setStatus] = useState<'loading'|'failed'|'more'|'end'>('loading')
  useEffect(() => {
    const controller = new AbortController()
    void (async () => {
      try {
        const params = new URLSearchParams({kind})
        if (before) params.set('before', String(before))
        const res = await api.current('/api/feed/places/' + encodeURIComponent(place.id) + '/posts?' + params,
          {signal:controller.signal,cache:'no-store'})
        if (!res.ok) throw Error('Place posts unavailable')
        const page = await res.json() as {items:Preview[];hasMore:boolean}
        if (controller.signal.aborted) return
        if (!Array.isArray(page.items)) throw Error('Invalid place posts')
        const items = page.items.filter(p => p.id > 0 && (!before || p.id < before))
        setPosts(prev => {
          const seen = new Set(prev.map(p => p.id))
          return [...prev, ...items.filter(p => !seen.has(p.id) && seen.add(p.id))]
        })
        setStatus(items.length && page.hasMore ? 'more' : 'end')
      } catch { if (!controller.signal.aborted) setStatus('failed') }
    })()
    return () => controller.abort()
  }, [api, place.id, kind, before, retry])
  const topics = [...new Set(posts.flatMap(p => p.topics ?? []))].slice(0,8)
  return <>
    {!!topics.length && <div className="flex flex-wrap items-center gap-2">
      <small className="text-muted-foreground">{t('discover.placeTopics')}</small>
      {topics.map(topic => <Link key={topic} className="text-sm font-medium text-primary hover:underline"
        to={'/discover?' + new URLSearchParams({tab:'topics', topic:topic.toLowerCase()})}># {topic}</Link>)}
    </div>}
    {posts.map(post => <article key={post.id} className="grid min-w-0 gap-2 rounded-xl border border-border bg-card p-4">
      <Link className="grid gap-2 text-foreground hover:text-primary" to={feedPostPath(post.id, post.author)}>
        <strong className="wrap-anywhere">{post.authorDisplayName || post.author}</strong>
        <small className="text-muted-foreground">{post.placeName} · <time dateTime={post.createdAt}>{formatUiDate(post.createdAt, locale, {dateStyle:'medium'})}</time></small>
        <span className="line-clamp-4 whitespace-pre-wrap wrap-anywhere">{parsePostExtras(post.content).caption || t('discover.viewPost')}</span>
      </Link>
      <Contribution request={request} place={place} post={post}/>
    </article>)}
    {!posts.length && status === 'end' && <p className="rounded-xl bg-secondary p-5 text-center">{t('discover.noPlacePosts')}</p>}
    {status === 'loading' && <p role="status">{t('common.loadingDots')}</p>}
    {status === 'more' && <button type="button" className={button} onClick={() => {setStatus('loading'); setBefore(posts[posts.length-1].id)}}>{t('discover.loadPosts')}</button>}
    {status === 'failed' && <button type="button" className={button} onClick={() => {setStatus('loading'); setRetry(n => n+1)}}>{t('discover.placeFailure')} · {t('common.retry')}</button>}
  </>
}

export default function PlacePosts(props:Props) {
  const t = useUiTranslation()
  const [kind,setKind] = useState('')
  return <>
    <div className="flex flex-wrap items-center justify-between gap-3">
      <h3 className="font-bold">{t('discover.placePosts')}</h3>
      <select className={button} aria-label={t('discover.placePosts')} value={kind} onChange={e => setKind(e.target.value)}>
        <option value="">{t('common.all')}</option>
        {filters.map(f => <option key={f} value={f}>{t(`discover.${f}` as const)}</option>)}
      </select>
    </div>
    <PublicPosts key={kind} {...props} kind={kind}/>
    <Contribution {...props}/>
  </>
}
