import DiscoverLoading from './DiscoverLoading'
import { useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import { ChevronDown, Flag, PencilLine, SlidersHorizontal } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { DropdownMenu, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuTrigger } from '@/shared/ui/dropdown-menu'
import { Textarea } from '@/shared/ui/textarea'
import type { Place } from '@/shared/api/places'
import { useLatest } from '@/shared/hooks/useLatest'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { placeCategories, type PlaceCategory } from '../lib/placeCategories'
import { parsePostExtras } from '../../feed'

type Preview = {id:number; author:string; authorDisplayName:string; placeName:string; content:string; topics:string[]; createdAt:string}
type Props = {request:ApiRequest; place:Place}
const action = 'h-auto min-h-control-touch whitespace-normal text-ui-label'

function Contribution({request,place,post}:Props & {post?:Preview}) {
  const t = useUiTranslation()
  const formId = useId()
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
  return <div className={post ? 'grid min-w-0 gap-2' : 'grid min-w-0 gap-3 rounded-ui-lg border border-border bg-card p-3 sm:p-4'}>
    <Button variant={post ? 'ghost' : 'outline'} className={action + ' justify-self-start'} disabled={busy}
      aria-expanded={open} aria-controls={open ? formId : undefined} onClick={() => setOpen(!open)}>
      {post ? <Flag size={16} aria-hidden="true"/> : <PencilLine size={16} aria-hidden="true"/>}
      {t(post ? 'discover.unrelated' : 'discover.placeFeedback')}
    </Button>
    {open && <form id={formId} className="grid min-w-0 gap-3" onSubmit={event => {event.preventDefault(); void submit()}}>
      {!post && <Textarea required minLength={5} maxLength={500} className="box-border min-h-24"
        disabled={busy} aria-label={t('discover.placeNote')} placeholder={t('discover.placeNote')} value={note} onChange={e => setNote(e.target.value)}/>}
      <div className="flex flex-wrap items-center justify-end gap-2">
        <Button variant="ghost" className={action} disabled={busy} onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
        <Button type="submit" className={action} disabled={busy || (!post && Array.from(note.trim()).length < 5)}>
          {t(post ? 'discover.unrelated' : 'discover.sendPlace')}
        </Button>
      </div>
      {state === 'failed' && <span className="text-ui-label text-destructive" role="alert">{t('discover.placeFailure')}</span>}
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
    {status === 'loading' && <DiscoverLoading layout="list" count={posts.length?1:3}/>}
    {status === 'more' && <Button variant="outline" className={action + ' justify-self-start'} onClick={() => {setStatus('loading'); setBefore(posts[posts.length-1].id)}}>{t('discover.loadPosts')}</Button>}
    {status === 'failed' && <Button variant="outline" className={action + ' justify-self-start'} onClick={() => {setStatus('loading'); setRetry(n => n+1)}}>{t('discover.placeFailure')} · {t('common.retry')}</Button>}
  </>
}

export default function PlacePosts({initialCategory,...props}:Props & {initialCategory?:PlaceCategory}) {
  const t = useUiTranslation()
  const [kind, setKind] = useState<string>(initialCategory ?? '')
  const selected = placeCategories.find(filter => filter === kind)
  const label = selected ? t(`discover.${selected}`) : t('common.all')
  return <>
    <div className="grid min-w-0 gap-2 rounded-ui-lg border border-border bg-card p-3 sm:flex sm:items-center sm:justify-between sm:px-4">
      <h3 className="m-0 text-ui-subtitle font-semibold">{t('discover.placePosts')}</h3>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button variant="outline" className={action + ' w-full justify-start data-[state=open]:bg-secondary sm:w-auto'}
            aria-label={t('discover.placePosts') + ' · ' + label}>
            <SlidersHorizontal size={16} className="text-primary" aria-hidden="true"/>
            {label}
            <ChevronDown size={16} className="ml-auto text-muted-foreground" aria-hidden="true"/>
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end" collisionPadding={12} className="max-h-(--radix-dropdown-menu-content-available-height) min-w-(--radix-dropdown-menu-trigger-width) overflow-y-auto">
          <DropdownMenuRadioGroup value={kind} onValueChange={setKind}>
            <DropdownMenuRadioItem value="">{t('common.all')}</DropdownMenuRadioItem>
            {placeCategories.map(filter => <DropdownMenuRadioItem key={filter} value={filter}>{t(`discover.${filter}`)}</DropdownMenuRadioItem>)}
          </DropdownMenuRadioGroup>
        </DropdownMenuContent>
      </DropdownMenu>
    </div>
    <PublicPosts key={kind} {...props} kind={kind}/>
    <Contribution {...props}/>
  </>
}
