import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { useEffect, useRef, useState } from 'react'
import { Button } from '@/shared/ui/button'
import DiscoverPostDialog from './DiscoverPostDialog'
import { ArrowLeft, Hash, MessageCircle, Heart, RefreshCw } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest } from '../../../shared/types/api'
import type { Post } from '../../feed'
import { feedPostPath } from '../../../shared/utils/feedPostPath'
import { parsePostExtras } from '../../feed'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import UserAvatar from '../../../shared/ui/UserAvatar'
const tones = ['bg-secondary text-primary', 'bg-composer-media/10 text-composer-media', 'bg-composer-location/10 text-composer-location']

type Topic = { key: string; name: string; postCount: number; authorCount: number; category?: string; description?: string; curated?: boolean; preference?: 'follow' | 'mute' | ''; recentCount?: number }

export type TopicFilters = {search?:string; category?:string; expanded?:boolean}
export default function TopicCommunities({ filters, onFiltersChange, request, query = '', preview = false, initialTopic, onSelectTopic }: { filters?:TopicFilters; onFiltersChange?:(value:TopicFilters)=>void; request: ApiRequest; query?: string; preview?: boolean; initialTopic?: string; onSelectTopic?: (key: string | null, replace?: boolean) => void }) {
  const tr = useUiTranslation()
  const requestRef = useLatest(request)
  const navigate = useLatest(onSelectTopic)
  const failedAppend = useRef(false)
  const writes = useRef(0)
  const [items, setItems] = useState<Topic[]>([])
  const [selected, setSelected] = useState<Topic | null>(initialTopic ? { key: initialTopic, name: initialTopic, postCount: -1, authorCount: -1 } : null)
  const [related, setRelated] = useState<Topic[]>([])
  const [preferenceBusy, setPreferenceBusy] = useState(false)
  const [preferenceError, setPreferenceError] = useState(false)
  const preferenceFlight = useRef(false)
  const [posts, setPosts] = useState<Post[]>([])
  const [more, setMore] = useState(false)
  const [busy, setBusy] = useState(true)
  const [error, setError] = useState(false)
  const [retry, setRetry] = useState(0)
  const revision = useRef(0)
  const flight = useRef<AbortController | null>(null)
  const offset = useRef(0)
  const section = useRef<HTMLElement>(null)
  const sentinel = useRef<HTMLDivElement>(null)
  const [localFilters,setLocalFilters]=useState<TopicFilters>({})
  const current = filters ?? localFilters
  const {search,category='',expanded=false}=current
  const update = (patch:TopicFilters)=>(onFiltersChange ?? setLocalFilters)({...current,...patch})
  const [activePost,setActivePost]=useState<number|null>(null)
  const queryKey = (search ?? query).trim().slice(0,80)
  const topicKey = selected?.key
  const pageSize = preview ? 4 : 10

  useEffect(() => {
    if (!topicKey) return
    const version = writes.current
    const controller = new AbortController()
    void (async () => {
      try {
        const response = await requestRef.current('/api/feed/topics?exact=1&q=' + encodeURIComponent(topicKey), { signal: controller.signal, cache: 'no-store' })
        if (!response.ok) return
        const data = await response.json() as Topic[]
        if (controller.signal.aborted || !Array.isArray(data) || !data[0]) return
        const topic = data[0]
        if (topic.key !== topicKey && navigate.current) {
          navigate.current(topic.key, true)
          return
        }
        setSelected(current => current?.key === topicKey && version === writes.current ? topic : current)
        if (!topic.category) return
        const relatedResponse = await requestRef.current('/api/feed/topics?limit=6&category=' + encodeURIComponent(topic.category), {signal: controller.signal})
        if (!relatedResponse.ok) return
        const items = await relatedResponse.json() as Topic[]
        if (!controller.signal.aborted && Array.isArray(items)) setRelated(items.filter(item => item.key !== topic.key).slice(0, 5))
      } catch { /* Topic posts remain usable if optional metadata fails. */ }
    })()
    return () => {controller.abort(); setRelated([])}
  }, [topicKey, requestRef, navigate, retry])

  function selectTopic(topic: Topic | null) {
    if (onSelectTopic) onSelectTopic(topic?.key ?? null)
    else setSelected(topic)
  }
  async function changePreference(preference: 'follow' | 'mute') {
    if (!selected || preferenceFlight.current) return
    const topic = selected
    const next = topic.preference === preference ? '' : preference
    preferenceFlight.current = true
    ++writes.current
    setPreferenceBusy(true); setPreferenceError(false)
    try {
      const response = await requestRef.current('/api/feed/topics/preference?key=' + encodeURIComponent(topic.key) + (next ? '&preference=' + next : ''), { method: next ? 'PUT' : 'DELETE' })
      if (!response.ok) throw Error('Topic preference failed')
      ++writes.current
      setSelected(current => current?.key === topic.key ? {...current, preference: next} : current)
      setItems(current => current.map(item => item.key === topic.key ? {...item, preference: next} : item))
      window.dispatchEvent(new Event('sovo:topic-preferences-changed'))
    } catch { setPreferenceError(true) }
    finally { preferenceFlight.current = false; setPreferenceBusy(false) }
  }

  async function load(append: boolean) {
    if (append && (flight.current || !more || (!topicKey && preview))) return
    const id = revision.current
    const controller = new AbortController()
    flight.current = controller
    setBusy(true); setError(false)
    try {
      const path = topicKey
        ? '/api/posts?scope=public&comments=preview&limit=15&topic=' + encodeURIComponent(topicKey) + (append ? '&before=' + posts.at(-1)?.id : '')
        : '/api/feed/topics?limit=' + pageSize + '&paged=1&offset=' + (append ? offset.current : 0) + '&q=' + encodeURIComponent(queryKey) + (category?'&category='+encodeURIComponent(category):'')
      const response = await requestRef.current(path, { signal: controller.signal, cache: 'no-store' })
      if (!response.ok) throw Error('Topic request failed')
      const data = await response.json()
      if (revision.current !== id || controller.signal.aborted) return
      if (topicKey) {
        const page = data as Post[]
        if (!Array.isArray(page)) throw Error('Invalid topic post page')
        const ids = new Set(append ? posts.map(post => post.id) : [])
        const fresh = page.filter(post => !ids.has(post.id) && ids.add(post.id))
        setPosts(old => append ? [...old, ...fresh] : fresh)
        setMore(page.length === 15 && fresh.length > 0)
      } else {
        const page = data as { items?: Topic[]; hasMore?: boolean; nextOffset?: number } | null
        const validItems = Array.isArray(page?.items) ? page.items.filter(topic => topic && typeof topic.key === 'string') : []
        const keys = new Set(append ? items.map(topic => topic.key) : [])
        const fresh = validItems.filter(topic => !keys.has(topic.key) && keys.add(topic.key))
        setItems(old => append ? [...old, ...fresh] : fresh)
        const previous = offset.current
        offset.current = Number.isSafeInteger(page?.nextOffset) ? page!.nextOffset! : previous + validItems.length
        setMore(Boolean(page?.hasMore) && offset.current > previous && !preview)
      }
    } catch {
      if (revision.current === id && !controller.signal.aborted) {
        failedAppend.current = append
        setError(true)
      }
    } finally {
      if (flight.current === controller) flight.current = null
      if (revision.current === id && !controller.signal.aborted) setBusy(false)
    }
  }
  const loadRef = useLatest(load)
  useEffect(() => {
    const id = ++revision.current
    offset.current = 0
    // Defer local reset and fetch to avoid a render cascade from the effect.
    let timer:number|undefined
    queueMicrotask(() => {
      if (revision.current !== id) return
      setItems([]); setPosts([]); setMore(false); setBusy(true); setError(false)
      if (!topicKey && queryKey) timer=window.setTimeout(()=>void loadRef.current(false),250)
      else void loadRef.current(false)
    })
    return () => { window.clearTimeout(timer); revision.current = id + 1; flight.current?.abort(); flight.current = null }
  }, [topicKey, queryKey, category, preview, retry, loadRef])

  const loadMoreRef = useLatest(() => { if (!busy && !error && more) void load(true) })
  const refreshRef = useLatest(() => { if (!flight.current) setRetry(v => v + 1) })
  useEffect(() => {
    const scroller = section.current?.closest<HTMLElement>('.explore-page')
    if (!scroller) return
    let last = scroller.scrollTop
    let touchY: number | null = null
    const scroll = () => {
      const current = scroller.scrollTop
      const bottom = sentinel.current?.getBoundingClientRect().top
      if (current > last && bottom !== undefined && bottom <= scroller.getBoundingClientRect().bottom + 100) loadMoreRef.current()
      last = current
    }
    const touchStart = (event: TouchEvent) => { touchY = scroller.scrollTop <= 0 ? event.touches[0]?.clientY ?? null : null }
    const touchEnd = (event: TouchEvent) => {
      if (touchY !== null && (event.changedTouches[0]?.clientY ?? touchY) - touchY > 75 && scroller.scrollTop <= 0) refreshRef.current()
      touchY = null
    }
    scroller.addEventListener('scroll', scroll, { passive: true })
    scroller.addEventListener('touchstart', touchStart, { passive: true })
    scroller.addEventListener('touchend', touchEnd, { passive: true })
    return () => {
      scroller.removeEventListener('scroll', scroll)
      scroller.removeEventListener('touchstart', touchStart)
      scroller.removeEventListener('touchend', touchEnd)
    }
  }, [loadMoreRef, refreshRef])
  if (preview && !selected && !busy && !error && items.length === 0) return null
  return <section ref={section} className="explore-communities grid gap-3">
    <div className="explore-section-heading flex-wrap"><h2>{tr('feed.topicCommunities')}</h2><Button variant="outline" size="icon" className="size-control-touch" type="button" disabled={busy} aria-label={tr('feed.topicRefresh')} title={tr('feed.topicRefresh')} onClick={() => refreshRef.current()}><RefreshCw size={18} /></Button>{selected && <Button variant="ghost" className="min-h-control-touch gap-1" onClick={() => selectTopic(null)}><ArrowLeft size={16} />{tr('discover.topics')}</Button>}</div>
    {!preview && !selected && <div className="grid min-w-0 gap-3">
      <DiscoverSearch label="discover.topicSearch" value={search ?? query} limit={80} onChange={value=>update({search:value})}/>
      <div className="flex flex-wrap gap-2">
        {(['','travel','food','stay','nature','culture','guides','qa','creative','transport','life','social','events'] as const).filter((key,index)=>expanded || index<5 || key===category).map(key=><Button key={key} variant={category===key?'secondary':'outline'} aria-pressed={category===key}
          className="h-auto min-h-control-touch rounded-full px-3 text-ui-label" onClick={()=>update({category:key})}>
          {key===''?tr('common.all'):tr(key==='nature'?'discover.scenery':`discover.${key}`)}
        </Button>)}
        <Button variant="ghost" aria-expanded={expanded} className="min-h-control-touch px-3 text-primary" onClick={()=>update({expanded:!expanded})}>{tr(expanded?'discover.fewerCategories':'discover.moreCategories')}</Button>
      </div>
    </div>}
    {selected ? <><div className="grid gap-2 rounded-xl border border-border bg-card p-4">
      <h3 className="text-lg font-bold text-primary"># {selected.name}</h3>
      <Link className="inline-flex min-h-control-touch items-center text-ui-label font-medium text-primary underline" to={'/discover?' + new URLSearchParams({tab:'travel',topic:selected.key})}>{tr('discover.hubNav')}</Link>
      {selected.description && <p className="text-sm text-muted-foreground">{selected.description}</p>}
      {selected.postCount >= 0 && <small className="text-muted-foreground">{tr('feed.topicStats', { posts: selected.postCount, authors: selected.authorCount })}</small>}
      <div className="flex flex-wrap gap-2">
        <button type="button" disabled={preferenceBusy} aria-pressed={selected.preference === 'follow'} className="min-h-control-touch rounded-ui-md border border-border bg-card px-3 py-2 text-ui-label text-foreground aria-pressed:bg-secondary aria-pressed:text-primary" onClick={() => void changePreference('follow')}>{tr(selected.preference === 'follow' ? 'feed.topicUnfollow' : 'feed.topicFollow')}</button>
        <button type="button" disabled={preferenceBusy} aria-pressed={selected.preference === 'mute'} className="min-h-control-touch rounded-ui-md border border-border bg-card px-3 py-2 text-ui-label text-foreground aria-pressed:bg-secondary aria-pressed:text-primary" onClick={() => void changePreference('mute')}>{tr(selected.preference === 'mute' ? 'feed.topicUnmute' : 'feed.topicMute')}</button>
      </div>
      {related.length > 0 && <div className="flex flex-wrap gap-2">{related.map(item => <button type="button" key={item.key} onClick={() => selectTopic(item)} className="rounded-full bg-secondary px-3 py-1 text-sm"># {item.name}</button>)}</div>}
      {preferenceError && <p role="alert" className="text-sm text-destructive">{tr('feed.communityLoadError')}</p>}
    </div>
      {posts.map(post => <article key={post.id} className="grid min-w-0 gap-2 rounded-xl border border-border bg-card p-4">
        <div className="flex min-w-0 items-center gap-2"><UserAvatar username={post.author} name={post.authorDisplayName || post.author} className="size-9 shrink-0" /><strong className="min-w-0 wrap-anywhere">{post.authorDisplayName || post.author}</strong></div>
        <button type="button" className="min-h-control-touch whitespace-pre-wrap border-0 bg-transparent p-0 text-left wrap-anywhere text-foreground" onClick={()=>setActivePost(post.id)}>{parsePostExtras(post.content).caption || tr('discover.previewPost')}</button>
        {!!post.attachments?.length && <div className="explore-post-media min-w-0 max-w-full rounded-ui-md bg-muted"><MediaAttachmentsView items={post.attachments} onImageClick={()=>setActivePost(post.id)}/></div>}
        <Link to={feedPostPath(post.id, post.author)} className="flex min-w-0 flex-wrap items-center gap-3 text-sm text-muted-foreground"><Heart size={16} />{post.likes} <MessageCircle size={16} />{post.commentCount ?? post.comments.length} · {tr('discover.viewPost')}</Link>
      </article>)}
      {activePost!==null && <DiscoverPostDialog posts={posts} id={activePost} select={setActivePost}/>}
    </> : <div className="grid min-w-0 grid-cols-[repeat(auto-fill,minmax(min(100%,15rem),1fr))] gap-3">{(preview ? items.slice(0,pageSize) : items).map((topic, index) => <button key={topic.key} type="button" className="explore-community-card min-h-0! gap-2 p-4! text-left transition-colors hover:border-primary! focus-visible:ring-2 focus-visible:ring-ring" onClick={() => selectTopic(topic)}>
      <span className="flex flex-wrap items-center justify-between gap-2"><span className={cn('grid size-10 place-items-center rounded-xl', tones[index % tones.length])}><Hash size={22} /></span>
      {!!topic.recentCount && <small className="text-primary">{tr('discover.weekPosts',{count:topic.recentCount})}</small>}</span>
      <strong className="wrap-anywhere">{topic.name}</strong>{topic.description && <span className="line-clamp-2 wrap-anywhere text-ui-label text-muted-foreground">{topic.description}</span>}{topic.preference === 'follow' && <small className="text-primary">{tr('feed.following')}</small>}<small className="text-muted-foreground">{tr('feed.topicStats', { posts: topic.postCount, authors: topic.authorCount })}</small>
    </button>)}</div>}
    <div ref={sentinel} aria-hidden="true" />
    {more && !error && <Button variant="outline" className="min-h-control-touch" disabled={busy} onClick={() => void load(true)}>{tr('feed.communityLoadMore')}</Button>}
    {busy && (posts.length || items.length ? <p role="status">{tr('common.loadingDots')}</p> : <DiscoverLoading layout={selected?'list':'topics'}/>)}
    {error && <Button variant="outline" className="h-auto min-h-control-touch whitespace-normal" onClick={() => failedAppend.current ? void load(true) : setRetry(v => v+1)}>{tr('feed.communityLoadError')} · {tr('common.retry')}</Button>}
    {!busy && !error && (selected ? posts.length === 0 : items.length === 0) && <p className="text-sm text-muted-foreground">{tr('feed.topicEmpty')}</p>}
  </section>
}
