import { useEffect, useRef, useState } from 'react'
import { ArrowLeft, Hash, MessageCircle, Heart, RefreshCw } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest } from '../../../shared/types/api'
import type { Post } from '../../feed'
import { feedPostPath } from '../../../shared/utils/feedPostPath'
import { parsePostExtras } from '../../feed'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import UserAvatar from '../../../shared/ui/UserAvatar'
type Topic = { key: string; name: string; postCount: number; authorCount: number }

export default function TopicCommunities({ request, query = '', preview = false }: { request: ApiRequest; query?: string; preview?: boolean }) {
  const tr = useUiTranslation()
  const requestRef = useLatest(request)
  const [items, setItems] = useState<Topic[]>([])
  const [selected, setSelected] = useState<Topic | null>(null)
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
  const queryKey = query.trim()
  const topicKey = selected?.key
  const pageSize = 10

  async function load(append: boolean) {
    if (append && (flight.current || !more || (!topicKey && preview))) return
    const id = revision.current
    const controller = new AbortController()
    flight.current = controller
    setBusy(true); setError(false)
    try {
      const path = topicKey
        ? '/api/posts?scope=public&comments=preview&limit=15&topic=' + encodeURIComponent(topicKey) + (append ? '&before=' + posts.at(-1)?.id : '')
        : '/api/feed/topics?limit=' + pageSize + '&paged=1&offset=' + (append ? offset.current : 0) + '&q=' + encodeURIComponent(queryKey)
      const response = await requestRef.current(path, { signal: controller.signal, cache: 'no-store' })
      if (!response.ok) throw Error('Topic request failed')
      const data = await response.json()
      if (revision.current !== id || controller.signal.aborted) return
      if (topicKey) {
        const page = data as Post[]
        setPosts(old => append ? [...old, ...page.filter(post => !old.some(existing => existing.id === post.id))] : page)
        setMore(page.length === 15)
      } else {
        const page = data as { items?: Topic[]; hasMore?: boolean; nextOffset?: number } | null
        const validItems = Array.isArray(page?.items) ? page.items.filter(topic => topic && typeof topic.key === 'string') : []
        setItems(old => append ? [...old, ...validItems.filter(topic => !old.some(existing => existing.key === topic.key))] : validItems)
        offset.current = Number.isSafeInteger(page?.nextOffset) ? page!.nextOffset! : 0
        setMore(Boolean(page?.hasMore) && !preview)
      }
    } catch {
      if (revision.current === id && !controller.signal.aborted) setError(true)
    } finally {
      if (flight.current === controller) flight.current = null
      if (revision.current === id && !controller.signal.aborted) setBusy(false)
    }
  }
  useEffect(() => {
    const id = ++revision.current
    offset.current = 0
    // Defer local reset and fetch to avoid a render cascade from the effect.
    queueMicrotask(() => {
      if (revision.current !== id) return
      setItems([]); setPosts([]); setMore(false); setBusy(true); setError(false)
      void load(false)
    })
    return () => { revision.current = id + 1; flight.current?.abort(); flight.current = null }
    // Only semantic query changes or explicit refresh may restart the request.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [topicKey, queryKey, preview, retry, requestRef])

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
  return <section ref={section} className="explore-communities grid gap-3">
    <div className="explore-section-heading"><h2>{tr('feed.topicCommunities')}</h2><button type="button" disabled={busy} aria-label={tr('feed.topicRefresh')} title={tr('feed.topicRefresh')} onClick={() => refreshRef.current()}><RefreshCw size={18} /></button>{selected && <button type="button" className="inline-flex items-center gap-1" onClick={() => setSelected(null)}><ArrowLeft size={16} />{tr('feed.community')}</button>}</div>
    {selected ? <><h3 className="text-lg font-bold text-primary"># {selected.name}</h3>
      {posts.map(post => <article key={post.id} className="grid min-w-0 gap-2 rounded-xl border border-border bg-card p-4">
        <div className="flex min-w-0 items-center gap-2"><UserAvatar username={post.author} name={post.authorDisplayName || post.author} className="size-9 shrink-0" /><strong className="min-w-0 wrap-anywhere">{post.authorDisplayName || post.author}</strong></div>
        <Link to={feedPostPath(post.id, post.author)} className="whitespace-pre-wrap wrap-anywhere text-foreground">{parsePostExtras(post.content).caption}</Link>
        {!!post.attachments?.length && <div className="min-w-0 max-w-full rounded-ui-md bg-muted [&_.media-attachments]:m-0! [&_.media-attachments]:w-full! [&_.media-attachments]:max-w-none! [&_.media-item]:min-w-0 [&_.media-item_img]:object-contain! [&_.media-item_video]:object-contain! [&_.media-count-1_.media-item_img]:min-h-0! [&_.media-count-1_.media-item_img]:max-h-[360px]! [&_.media-count-1_.media-item_img]:h-auto!"><MediaAttachmentsView items={post.attachments} /></div>}
        <Link to={feedPostPath(post.id, post.author)} className="flex min-w-0 flex-wrap items-center gap-3 text-sm text-muted-foreground"><Heart size={16} />{post.likes} <MessageCircle size={16} />{post.commentCount ?? post.comments.length} · {tr('discover.viewPost')}</Link>
      </article>)}
    </> : <div className="explore-community-grid">{items.map(topic => <button key={topic.key} type="button" className="explore-community-card text-left" onClick={() => setSelected(topic)}>
      <span className="grid size-10 place-items-center rounded-xl bg-secondary text-primary"><Hash size={22} /></span>
      <strong className="wrap-anywhere">{topic.name}</strong><small className="text-muted-foreground">{tr('feed.topicStats', { posts: topic.postCount, authors: topic.authorCount })}</small>
    </button>)}</div>}
    <div ref={sentinel} aria-hidden="true" />
    {more && !error && <button type="button" disabled={busy} onClick={() => void load(true)}>{tr('feed.communityLoadMore')}</button>}
    {busy && <p role="status">{tr('common.loadingDots')}</p>}
    {error && <button type="button" onClick={() => setRetry(v => v+1)}>{tr('feed.communityLoadError')} · {tr('common.retry')}</button>}
    {!busy && !error && (selected ? posts.length === 0 : items.length === 0) && <p className="text-sm text-muted-foreground">{tr('feed.topicEmpty')}</p>}
  </section>
}
