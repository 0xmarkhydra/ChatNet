import DiscoverLoading from './DiscoverLoading'
import { useEffect, useId, useState } from 'react'
import { Link } from 'react-router-dom'
import UserAvatar from '@/shared/ui/UserAvatar'
import { ArrowRight, ChevronDown, Flag, MapPin, Newspaper, PencilLine, SlidersHorizontal } from 'lucide-react'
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
  if (state === 'done') return <small role="status" className="text-ui-label text-primary">{t('discover.placeSent')}</small>
  return <div className={post ? 'grid min-w-0 gap-2' : 'grid min-w-0 gap-3 rounded-ui-lg border border-border bg-card p-3 sm:p-4'}>
    <Button variant={post ? 'ghost' : 'outline'} className={post ? 'absolute right-2 top-3 size-control-touch rounded-full px-0 text-muted-foreground hover:text-destructive sm:right-4' : action + ' justify-self-start'}
      title={post ? t('discover.unrelated') : undefined} disabled={busy}
      aria-expanded={open} aria-controls={open ? formId : undefined} onClick={() => setOpen(!open)}>
      {post ? <Flag size={16} aria-hidden="true"/> : <PencilLine size={16} aria-hidden="true"/>}
      {post ? <span className="sr-only">{t('discover.unrelated')}</span> : t('discover.placeFeedback')}
    </Button>
    {open && <form id={formId} className={post ? 'mt-3 grid min-w-0 gap-2 rounded-ui-md bg-muted p-2' : 'grid min-w-0 gap-3'} onSubmit={event => {event.preventDefault(); void submit()}}>
      {!post && <Textarea required minLength={5} maxLength={500} className="box-border min-h-24"
        disabled={busy} aria-label={t('discover.placeNote')} placeholder={t('discover.placeNote')} value={note} onChange={e => setNote(e.target.value)}/>}
      <div className="flex flex-wrap items-center justify-end gap-2">
        <Button variant="ghost" className={action} disabled={busy} onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
        <Button type="submit" variant={post ? 'destructive' : 'default'} className={action + ' max-w-full wrap-anywhere'} disabled={busy || (!post && Array.from(note.trim()).length < 5)}>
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
    {!!topics.length && <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 border-t border-border-subtle px-4 py-2 sm:px-5">
      <span className="text-ui-caption text-muted-foreground">{t('discover.placeTopics')}</span>
      {topics.map(topic => <Link key={topic} className="inline-flex min-h-control-touch max-w-full items-center rounded-full bg-secondary px-3 text-ui-label font-medium text-primary! no-underline! hover:bg-primary/15 focus-visible:ring-2 focus-visible:ring-ring"
        to={'/discover?' + new URLSearchParams({tab:'topics', topic:topic.toLowerCase()})}>
        <span className="truncate">#{topic}</span>
      </Link>)}
    </div>}
    {posts.map(post => {
      const name = post.authorDisplayName || post.author
      const caption = parsePostExtras(post.content).caption
      return <article key={post.id} className="relative min-w-0 border-t border-border-subtle px-4 py-4 sm:px-5">
        <Link className="group/post grid min-w-0 gap-3 rounded-ui-md text-foreground! no-underline! focus-visible:outline-2 focus-visible:outline-offset-4 focus-visible:outline-ring"
          to={feedPostPath(post.id, post.author)}>
          <div className="flex min-w-0 items-center gap-3 pr-10">
            <UserAvatar name={name} username={post.author} size="md" />
            <div className="grid min-w-0 gap-1">
              <strong className="truncate text-ui-body font-semibold">{name}</strong>
              <div className="flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-ui-caption text-muted-foreground">
                <span className="inline-flex min-w-0 max-w-full items-center gap-1 font-medium text-primary">
                  <MapPin size={14} className="shrink-0" aria-hidden="true"/>
                  <span className="truncate">{post.placeName || place.name}</span>
                </span>
                <time className="inline-flex items-center gap-2 before:size-1 before:rounded-full before:bg-muted-foreground/60" dateTime={post.createdAt}>{formatUiDate(post.createdAt, locale, {dateStyle:'medium'})}</time>
              </div>
            </div>
          </div>
          <div className="flex min-w-0 flex-wrap items-end justify-between gap-x-4 gap-y-2 sm:pl-13">
            {caption && <span className="line-clamp-4 min-w-0 flex-1 basis-64 whitespace-pre-wrap wrap-anywhere text-ui-body leading-relaxed">{caption}</span>}
            <span className="inline-flex items-center gap-1 text-ui-label font-semibold text-primary group-hover/post:underline">
              {t('discover.viewPost')}<ArrowRight size={16} aria-hidden="true"/>
            </span>
          </div>
        </Link>
        <Contribution request={request} place={place} post={post}/>
      </article>
    })}
    {!posts.length && status === 'end' && <p role="status" className="m-0 border-t border-border-subtle px-4 py-8 text-center text-ui-label text-muted-foreground">{t('discover.noPlacePosts')}</p>}
    {status === 'loading' && <DiscoverLoading layout="list" count={posts.length?1:3}/>}
    {status === 'more' && <Button variant="outline" className={action + ' mx-4 mb-4 justify-self-center'} onClick={() => {setStatus('loading'); setBefore(posts[posts.length-1].id)}}>{t('discover.loadPosts')}</Button>}
    {status === 'failed' && <Button variant="outline" className={action + ' mx-4 mb-4 justify-self-center'} onClick={() => {setStatus('loading'); setRetry(n => n+1)}}>{t('discover.placeFailure')} · {t('common.retry')}</Button>}
  </>
}

export default function PlacePosts({initialCategory,...props}:Props & {initialCategory?:PlaceCategory}) {
  const t = useUiTranslation()
  const heading = useId()
  const [kind, setKind] = useState<string>(initialCategory ?? '')
  const selected = placeCategories.find(filter => filter === kind)
  const label = selected ? t(`discover.${selected}`) : t('common.all')
  return <>
    <section aria-labelledby={heading} className="grid min-w-0 rounded-ui-lg border border-border bg-card shadow-ui-sm">
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-3 px-4 py-3 sm:px-5">
        <h3 id={heading} className="m-0 flex min-w-0 items-center gap-2 wrap-anywhere text-ui-subtitle font-semibold">
          <span className="grid size-9 shrink-0 place-items-center rounded-ui-md bg-secondary text-primary"><Newspaper size={19} aria-hidden="true"/></span>
          {t('discover.placePosts')}
        </h3>
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button variant="outline" className={action + ' max-w-full rounded-full bg-card px-3 data-[state=open]:bg-secondary'}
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
    </section>
    <Contribution {...props}/>
  </>
}