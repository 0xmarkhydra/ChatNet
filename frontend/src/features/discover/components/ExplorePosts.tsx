import { useUiTranslation, useUiLocale, formatUiNumber, formatUiRelativeTime } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { ArrowRight, ChevronDown, Compass, FileText, Globe, Heart, LocateFixed, MapPin, MessageCircle, SlidersHorizontal } from 'lucide-react'
import type { ApiRequest } from '../../../shared/types/api'
import type { Post } from '../../feed'
import { useLatest } from '../../../shared/hooks/useLatest'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { feedPostPath } from '../../../shared/utils/feedPostPath'
import { parsePostExtras, PostExtrasView, PostTopicLinks, PostLocationTag } from '../../feed'
import { Button } from '../../../shared/ui/button'
import { cn } from '@/shared/lib/utils'
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem } from '../../../shared/ui/dropdown-menu'
import {
  listExplorePosts, listPublicExplorePosts, EXPLORE_STORIES_PAGE_SIZE,
  type ExplorePostCursor, type ExplorePostLocation,
} from '../api/explore'
import type { ExplorePost } from '../postTypes'
import { getCurrentPositionSmart, geolocationErrorMessage } from '../lib/geolocation'

function distanceLabel(meters: number, trUi: ReturnType<typeof useUiTranslation>, locale: string) {
  if (meters < 100) return trUi('discover.under100')
  return trUi('discover.distance', { count: formatUiNumber(meters / 1000, locale, { maximumFractionDigits: 1 }) })
}

type Props = { request: ApiRequest; preview: boolean; onViewAll: () => void; query?: string; fixedRadiusKm?: number }

export default function ExplorePosts({ request, preview, onViewAll, query = '', fixedRadiusKm }: Props) {
  const trUi = useUiTranslation()
  const [mode, setMode] = useState<'latest' | 'nearby'>(fixedRadiusKm === undefined ? 'latest' : 'nearby')
  const [selectedRadiusKm, setRadiusKm] = useState(5)
  const radiusKm = fixedRadiusKm ?? selectedRadiusKm
  const [location, setLocation] = useState<ExplorePostLocation | null>(null)
  const [locating, setLocating] = useState(false)
  const [locationError, setLocationError] = useState('')
  const [revision, setRevision] = useState(0)
  const locationFlight = useRef(false)
  const locationRevision = useRef(0)
  useEffect(() => () => { ++locationRevision.current; locationFlight.current = false }, [])

  async function locate() {
    if (locationFlight.current) return
    locationFlight.current = true
    const attempt = ++locationRevision.current
    setLocating(true)
    setLocationError('')
    setLocation(null)
    try {
      const { coords } = await getCurrentPositionSmart()
      if (attempt !== locationRevision.current) return
      if (!Number.isFinite(coords.latitude) || !Number.isFinite(coords.longitude) ||
        Math.abs(coords.latitude) > 90 || Math.abs(coords.longitude) > 180) throw new Error(trUi('discover.invalidLocation'))
      setLocation({ latitude: coords.latitude, longitude: coords.longitude })
      setRevision(value => value + 1)
    } catch (error) {
      const message = await geolocationErrorMessage(error)
      if (attempt === locationRevision.current) setLocationError(message)
    } finally {
      if (attempt === locationRevision.current) {
        locationFlight.current = false
        setLocating(false)
      }
    }
  }

  const locateRef = useLatest(locate)
  useEffect(() => {
    if (fixedRadiusKm === undefined) return
    let active = true
    queueMicrotask(() => { if (active) void locateRef.current() })
    return () => { active = false }
  }, [fixedRadiusKm, locateRef])

  function showNearby() {
    setMode('nearby')
    if (!location && !locating) void locate()
  }

  const nearby = mode === 'nearby'
  return <section className="mx-auto grid w-full max-w-160 min-w-0 gap-ui-3" aria-labelledby="explore-posts-title">
    <div className="grid gap-ui-3 rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm">
      <div className="flex flex-wrap items-center justify-between gap-ui-2">
        <div className="flex min-w-0 items-center gap-ui-3">
          <span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-secondary text-primary">
            {nearby ? <MapPin size={20} aria-hidden="true" /> : <Compass size={20} aria-hidden="true" />}
          </span>
          <div className="grid min-w-0 gap-1">
            <h2 id="explore-posts-title" className="explore-posts-heading">{trUi('discover.storiesTitle')}</h2>
            <span className="text-ui-caption text-muted-foreground">{trUi(nearby ? 'discover.publicNearest' : 'discover.latestHint')}</span>
          </div>
        </div>
        {preview && <Button variant="ghost" size="sm" onClick={onViewAll}>{trUi('discover.allPosts')} <ArrowRight size={16} aria-hidden="true" /></Button>}
      </div>
      {fixedRadiusKm === undefined && <div className="flex flex-wrap items-center gap-ui-2" role="group" aria-label={trUi('discover.storiesTitle')}>
        <Button variant={nearby ? 'outline' : 'secondary'} aria-pressed={!nearby} className="min-h-control-touch" onClick={() => setMode('latest')}>
          {trUi('discover.showLatest')}
        </Button>
        <Button variant={nearby ? 'secondary' : 'outline'} aria-pressed={nearby} className="min-h-control-touch" onClick={showNearby}>
          {trUi('discover.showNearby')}
        </Button>
        <Button variant={nearby ? 'outline' : 'ghost'} className="min-h-control-touch flex-1" disabled={locating} onClick={showNearby}>
          <LocateFixed size={17} aria-hidden="true" />{trUi(location ? 'discover.updateLocation' : 'discover.findPostsNear')}
        </Button>
      </div>}
      {nearby && <div className="flex flex-wrap items-center gap-ui-2">
        {fixedRadiusKm !== undefined ? <span className="inline-flex items-center gap-2 text-ui-label font-semibold text-muted-foreground"><MapPin size={16} aria-hidden="true" />{radiusKm} km</span> : <DropdownMenu modal={false}>
          <DropdownMenuTrigger asChild>
            <Button variant="outline" disabled={locating} aria-label={trUi("common.ui.postRadius")} className="group min-h-control-touch gap-ui-2 rounded-ui-md bg-muted px-ui-3 font-normal data-[state=open]:border-primary data-[state=open]:bg-secondary">
              <SlidersHorizontal size={16} className="text-muted-foreground" aria-hidden="true" />
              <span className="text-muted-foreground">{trUi('discover.radius')}</span>
              <span className="font-semibold tabular-nums">{radiusKm} km</span>
              <ChevronDown size={16} className="text-muted-foreground transition-transform group-data-[state=open]:rotate-180 motion-reduce:transition-none" aria-hidden="true" />
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="start" sideOffset={8} collisionPadding={12} className="w-[var(--radix-dropdown-menu-trigger-width)] min-w-44 rounded-ui-lg p-ui-1 shadow-ui-overlay">
            <DropdownMenuLabel>{trUi('discover.searchRadius')}</DropdownMenuLabel>
            <DropdownMenuRadioGroup value={String(radiusKm)} onValueChange={value => setRadiusKm(Number(value))}>
              {[1, 5, 10, 25, 50].map(radius => <DropdownMenuRadioItem key={radius} value={String(radius)}>{radius} km</DropdownMenuRadioItem>)}
            </DropdownMenuRadioGroup>
          </DropdownMenuContent>
        </DropdownMenu>}
        <p className="text-ui-caption leading-relaxed">{trUi('discover.postPrivacy')}</p>
      </div>}
      {locating && <p role="status" className="text-ui-label">{trUi("discover.locating")}</p>}
      {locationError && <div role="alert" className="grid gap-ui-2 rounded-ui-sm border border-destructive/30 bg-destructive/5 p-ui-3 text-destructive">{locationError} <Button variant="secondary" size="sm" onClick={() => void locate()}>{trUi("common.retry")}</Button></div>}
    </div>
    {!nearby && <LatestPostResults request={request} preview={preview} query={query} />}
    {nearby && !location && !locating && !locationError && <div className="grid justify-items-center gap-ui-2 rounded-ui-lg border border-border bg-card p-ui-6 text-center">
      <span className="grid size-12 place-items-center rounded-ui-lg bg-muted text-muted-foreground"><FileText size={23} aria-hidden="true" /></span>
      <strong className="text-ui-body">{trUi('discover.nearbyShares')}</strong>
      <p className="text-ui-label leading-relaxed">{trUi(fixedRadiusKm === undefined ? 'discover.chooseRadius' : 'discover.postPrivacy')}</p>
    </div>}
    {nearby && location && <NearbyPostResults key={revision + ':' + radiusKm} request={request} location={location} radiusKm={radiusKm} preview={preview} query={query} />}
  </section>
}

function ResultNotes({ loading, error, empty, loadingText, errorText, emptyText, retryLabel, onRetry }: {
  loading: boolean; error: boolean; empty: boolean; loadingText: string; errorText: string; emptyText: string; retryLabel: string; onRetry: () => void
}) {
  if (loading) return <p role="status" className="rounded-ui-lg border border-border bg-card p-ui-4 text-center text-ui-label">{loadingText}</p>
  if (error) return <div role="alert" className="flex flex-wrap items-center gap-ui-2 rounded-ui-sm border border-destructive/30 bg-destructive/5 p-ui-3 text-destructive">
    {errorText} <Button variant="secondary" size="sm" onClick={onRetry}>{retryLabel}</Button>
  </div>
  if (!empty) return null
  return <p className="rounded-ui-lg border border-border bg-card p-ui-4 text-center text-ui-label leading-relaxed">{emptyText}</p>
}

function LatestPostResults({ request, preview, query }: { request: ApiRequest; preview: boolean; query: string }) {
  const trUi = useUiTranslation()
  const requestRef = useLatest(request)
  const [page, setPage] = useState<{ before: number | null; attempt: number }>({ before: null, attempt: 0 })
  const [result, setResult] = useState<{ posts: Post[]; attempt: number; error: boolean; hasMore: boolean }>({ posts: [], attempt: -1, error: false, hasMore: false })
  const { before, attempt } = page
  const loading = result.attempt !== attempt
  useEffect(() => {
    const controller = new AbortController()
    void listPublicExplorePosts(requestRef.current, controller.signal, before).then(
      posts => {
        if (controller.signal.aborted) return
        setResult(current => ({
          posts: before ? [...current.posts, ...posts.filter(post => !current.posts.some(existing => existing.id === post.id))] : posts,
          attempt, error: false, hasMore: posts.length === EXPLORE_STORIES_PAGE_SIZE,
        }))
      },
      () => { if (!controller.signal.aborted) setResult(current => ({ ...current, attempt, error: true })) },
    )
    return () => controller.abort()
  }, [before, attempt, requestRef])

  const keyword = query.trim().toLocaleLowerCase('vi-VN')
  const matching = result.posts.filter(post => !keyword || [post.author, post.authorDisplayName, post.content].some(value => value?.toLocaleLowerCase('vi-VN').includes(keyword)))
  const posts = preview ? matching.slice(0, 3) : matching
  return <>
    <div className="grid min-w-0 gap-ui-3" aria-busy={loading}>
      {posts.map(post => <DiscoverPostCard key={post.id} post={post} />)}
    </div>
    <ResultNotes loading={loading} error={result.error} empty={posts.length === 0}
      loadingText={trUi('discover.storiesLoading')} errorText={trUi('discover.latestFailed')}
      emptyText={trUi(keyword ? 'common.noMatching' : 'discover.latestEmpty')} retryLabel={trUi('common.retry')}
      onRetry={() => setPage(current => ({ ...current, attempt: current.attempt + 1 }))} />
    {!loading && !result.error && !preview && result.hasMore && posts.length > 0 &&
      <Button variant="outline" className="min-h-control-touch w-full" onClick={() => setPage(current => ({ before: result.posts.at(-1)?.id ?? null, attempt: current.attempt + 1 }))}>{trUi('discover.loadLatest')}</Button>}
  </>
}

function NearbyPostResults({ request, location, radiusKm, preview, query }: { request: ApiRequest; location: ExplorePostLocation; radiusKm: number; preview: boolean; query: string }) {
  const trUi = useUiTranslation()
  const requestRef = useLatest(request)
  const [page, setPage] = useState<{ cursor: ExplorePostCursor | null; attempt: number }>({ cursor: null, attempt: 0 })
  const [result, setResult] = useState<{ posts: ExplorePost[]; attempt: number; error: string; nextCursor: ExplorePostCursor | null }>({ posts: [], attempt: -1, error: '', nextCursor: null })
  const { cursor, attempt } = page
  const loading = result.attempt !== attempt
  useEffect(() => {
    const controller = new AbortController()
    void listExplorePosts(requestRef.current, controller.signal, location, radiusKm, cursor).then(
      data => {
        if (controller.signal.aborted) return
        setResult(current => ({
          posts: cursor ? [...current.posts, ...data.posts.filter(post => !current.posts.some(existing => existing.id === post.id))] : data.posts,
          attempt, error: '', nextCursor: data.nextCursor,
        }))
      },
      (error: unknown) => {
        if (!controller.signal.aborted) setResult(current => ({ ...current, attempt, error: error instanceof Error && error.message ? error.message : 'Không tải được bài viết công khai. Hãy kiểm tra kết nối mạng.' }))
      },
    )
    return () => controller.abort()
  }, [cursor, attempt, requestRef, location, radiusKm])

  const keyword = query.trim().toLocaleLowerCase('vi-VN')
  const matchingPosts = result.posts.filter(post => !keyword || [post.author, post.authorDisplayName, post.content].some(value => value?.toLocaleLowerCase('vi-VN').includes(keyword)))
  const posts = preview ? matchingPosts.slice(0, 3) : matchingPosts
  const failed = result.error === 'Không tải được bài viết công khai. Hãy kiểm tra kết nối mạng.'
  return <>
    <div className="grid min-w-0 gap-ui-3" aria-busy={loading}>
      {posts.map(post => <DiscoverPostCard key={post.id} post={post} distanceMeters={post.distanceMeters} />)}
    </div>
    <ResultNotes loading={loading} error={Boolean(result.error)} empty={posts.length === 0}
      loadingText={trUi('discover.postsLoading', { count: radiusKm })} errorText={failed ? trUi('discover.postsFailed') : result.error}
      emptyText={trUi(keyword ? 'common.noMatching' : 'discover.postsEmpty', { count: radiusKm })} retryLabel={trUi('common.retry')}
      onRetry={() => setPage(current => ({ ...current, attempt: current.attempt + 1 }))} />
    {!loading && !result.error && !preview && result.nextCursor &&
      <Button variant="outline" className="min-h-control-touch w-full" onClick={() => setPage(current => ({ cursor: result.nextCursor, attempt: current.attempt + 1 }))}>{trUi("discover.loadPosts")}</Button>}
  </>
}

function DiscoverPostCard({ post, distanceMeters }: { post: Post; distanceMeters?: number }) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const navigate = useNavigate()
  const extras = parsePostExtras(post.content)
  const postPath = feedPostPath(post.id, post.author)
  const profilePath = (username: string) => '/users/' + encodeURIComponent(username)
  const comments = post.commentCount ?? post.comments?.length ?? 0
  return <article className="grid min-w-0 gap-ui-2 overflow-hidden rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm">
    <header className="flex min-w-0 flex-wrap items-center gap-ui-3">
      <Link to={profilePath(post.author)} aria-label={trUi('common.ui.viewProfileNamed', { v1: post.authorDisplayName || post.author })} className="shrink-0 rounded-full focus-visible:outline-2 focus-visible:outline-ring">
        <UserAvatar name={post.authorDisplayName || post.author} username={post.author} className="avatar size-10 shrink-0" />
      </Link>
      <div className="grid min-w-0 flex-1 gap-0.5">
        <Link className="truncate text-ui-body font-semibold text-foreground no-underline hover:underline" to={profilePath(post.author)}>{post.authorDisplayName || post.author}</Link>
        <span className="flex flex-wrap items-center gap-1 text-ui-caption text-muted-foreground">
          <Globe size={13} aria-hidden="true" />{trUi('common.public')}
          {' · '}<time dateTime={post.createdAt}>{formatUiRelativeTime(post.createdAt, locale, trUi('feed.justNow'))}</time>
        </span>
      </div>
      {distanceMeters !== undefined && <span className="inline-flex max-w-full shrink-0 items-center gap-1 rounded-full bg-secondary px-ui-2 py-1 text-ui-caption font-semibold text-primary">
        <MapPin size={14} aria-hidden="true" />{distanceLabel(distanceMeters, trUi, locale)}
      </span>}
    </header>
    <div className="grid min-w-0 gap-ui-2">
      <PostExtrasView extras={extras} onAuthorOpen={username => navigate(profilePath(username))} hideLocation />
      {extras.caption && <div className="line-clamp-5 whitespace-pre-wrap wrap-anywhere text-ui-body leading-relaxed text-foreground">{extras.caption}</div>}
      <PostTopicLinks post={post} />
      <PostLocationTag post={post} />
    </div>
    {!!post.attachments?.length && <div className="explore-post-media explore-post-media-nearby min-w-0 overflow-hidden rounded-ui-md bg-muted">
      <MediaAttachmentsView items={post.attachments} onImageClick={() => navigate(postPath)} />
    </div>}
    <footer className="flex min-w-0 flex-wrap items-center gap-ui-3 border-t border-border-subtle pt-ui-2 text-ui-caption text-muted-foreground">
      <span className={cn('inline-flex items-center gap-1', post.liked && 'font-semibold text-reaction-like')}>
        <Heart size={15} fill={post.liked ? 'currentColor' : 'none'} aria-hidden="true" />{formatUiNumber(post.likes ?? 0, locale)}
      </span>
      <span className="inline-flex items-center gap-1"><MessageCircle size={15} aria-hidden="true" />{formatUiNumber(comments, locale)}</span>
      <Button asChild variant="ghost" size="sm" className="ml-auto text-muted-foreground hover:text-primary">
        <Link to={postPath} className="no-underline">{trUi('discover.viewPost')} <ArrowRight size={16} aria-hidden="true" /></Link>
      </Button>
    </footer>
  </article>
}
