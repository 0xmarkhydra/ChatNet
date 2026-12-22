import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { ArrowRight, Heart, MessageCircle, LayoutGrid, List, ChevronDown, FileText, Globe, LocateFixed, MapPin, SlidersHorizontal } from 'lucide-react'
import type { ApiRequest } from '../../../shared/types/api'
import { useLatest } from '../../../shared/hooks/useLatest'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { feedPostPath } from '../../../shared/utils/feedPostPath'
import { parsePostExtras, PostExtrasView } from '../../feed'
import { Button } from '../../../shared/ui/button'
import { DropdownMenu, DropdownMenuTrigger, DropdownMenuContent, DropdownMenuLabel, DropdownMenuRadioGroup, DropdownMenuRadioItem } from '../../../shared/ui/dropdown-menu'
import { DiscoveryError, discoveryErrorKey, listExplorePosts, type ExplorePost, type ExplorePostCursor, type ExplorePostLocation } from '../api/explore'
import GlobalPosts from './GlobalPosts'
import DiscoverPostDialog from './DiscoverPostDialog'
import { getCurrentPositionSmart, geolocationErrorMessage } from '../lib/geolocation'

function distanceLabel(meters: number, trUi: ReturnType<typeof useUiTranslation>, locale: string) {
  if (meters < 100) return trUi('discover.under100')
  return trUi('discover.distance', { count: formatUiNumber(meters / 1000, locale, { maximumFractionDigits: 1 }) })
}

export default function ExplorePosts({ request, preview, onViewAll, query = '', fixedRadiusKm }: { request: ApiRequest; preview: boolean; onViewAll: () => void; query?: string; fixedRadiusKm?: number }) {
  const trUi = useUiTranslation()

  const [grid, setGrid] = useState(true)
  const [term,setTerm]=useState<string|null>(null)
  const keyword = (term ?? query).trim().slice(0,100)
  const canSwitch = !preview && fixedRadiusKm === undefined
  const [selectedRadiusKm, setRadiusKm] = useState(5)
  const radiusKm = fixedRadiusKm ?? selectedRadiusKm
  const [location, setLocation] = useState<ExplorePostLocation | null>(null)
  const global = (canSwitch || preview) && !location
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
    try {
      const { coords } = await getCurrentPositionSmart()
      if (attempt !== locationRevision.current) return
      if (!Number.isFinite(coords.latitude) || !Number.isFinite(coords.longitude) ||
        Math.abs(coords.latitude) > 90 || Math.abs(coords.longitude) > 180) throw new Error('Tọa độ không hợp lệ.')
      if (!location) setGrid(false)
      setLocation({ latitude: coords.latitude, longitude: coords.longitude })
      setRevision(value => value + 1)
    } catch (error) {
      const message = await geolocationErrorMessage(error, trUi)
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

  return <section className={'mx-auto grid w-full min-w-0 gap-ui-3 ' + (canSwitch && grid ? '' : 'max-w-160')} aria-labelledby="explore-posts-title">
    <div className="grid gap-ui-3 rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm">
      <div className={'flex items-center justify-between gap-ui-2 '+(preview?'flex-wrap':'')}>
        <div className="flex min-w-0 items-center gap-ui-3">
          <span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-secondary text-primary">{global ? <Globe size={20}/> : <MapPin size={20} aria-hidden="true" />}</span>
          <div className="grid min-w-0 gap-1">
            <h2 id="explore-posts-title" className="explore-posts-heading">{trUi(global?'discover.globalPosts':'discover.postsAround')}</h2>
            <span className="text-ui-caption text-muted-foreground">{trUi(global?'discover.globalHint':'discover.publicNearest')}</span>
          </div>
        </div>
        {canSwitch && <Button variant="outline" className="min-h-control-touch max-sm:size-control-touch max-sm:px-0" title={trUi(grid ? 'discover.listView' : 'discover.gridView')} onClick={() => setGrid(!grid)}>
          {grid ? <List size={17} /> : <LayoutGrid size={17} />}<span className="max-sm:sr-only">{trUi(grid ? 'discover.listView' : 'discover.gridView')}</span>
        </Button>}
        {preview && <Button variant="ghost" size="sm" onClick={onViewAll} >{trUi('discover.allPosts')} <ArrowRight size={16} aria-hidden="true" /></Button>}
      </div>
      {canSwitch && <DiscoverSearch label="discover.postSearch" value={term ?? query} onChange={setTerm}/>}
      <div className="flex flex-wrap items-center gap-ui-2">
        {canSwitch && (location || locationError || locating) && <Button variant="outline" className="min-h-control-touch" onClick={()=>{
          ++locationRevision.current
          locationFlight.current=false
          setLocation(null); setLocating(false); setLocationError(''); setGrid(true)
        }}><Globe size={16}/>{trUi('discover.globalPosts')}</Button>}
        {global ? null : fixedRadiusKm !== undefined ? <span className="inline-flex items-center gap-2 text-ui-label font-semibold text-muted-foreground"><MapPin size={16} aria-hidden="true" />{radiusKm} km</span> : <DropdownMenu modal={false}>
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
        <Button variant={global?'outline':'default'} className="h-auto min-h-control-touch min-w-0 flex-auto whitespace-normal sm:flex-none" disabled={locating} onClick={() => void locate()}><LocateFixed size={17} />{trUi(location ? 'discover.updateLocation' : 'discover.findPostsNear')}</Button>
        <p className="min-w-0 flex-auto text-ui-caption leading-relaxed text-muted-foreground sm:flex-1">{trUi('discover.postPrivacy')}</p>
      </div>
      {locating && <p role="status" className="text-ui-label">{trUi("discover.locating")}</p>}
      {locationError && <div role="alert" className="grid gap-ui-2 rounded-ui-sm border border-destructive/30 bg-destructive/5 p-ui-3 text-destructive">{locationError} <Button variant="secondary" size="sm" onClick={() => void locate()}>{trUi("common.retry")}</Button></div>}
    </div>
    {global && <GlobalPosts request={request} query={term ?? query} grid={preview || grid} preview={preview}/>}
    {fixedRadiusKm !== undefined && !location && !locating && !locationError && <div className="grid justify-items-center gap-ui-2 rounded-ui-lg border border-border bg-card p-ui-6 text-center">
      <span className="grid size-12 place-items-center rounded-ui-lg bg-muted text-muted-foreground"><FileText size={23} aria-hidden="true" /></span>
      <strong className="text-ui-body">{trUi('discover.nearbyShares')}</strong>
      <p className="text-ui-label leading-relaxed">{trUi(fixedRadiusKm === undefined ? 'discover.chooseRadius' : 'discover.postPrivacy')}</p>
    </div>}
    {location && <NearbyPostResults grid={canSwitch && grid} key={revision + ':' + radiusKm + ':' + keyword} request={request} location={location} radiusKm={radiusKm} preview={preview} query={keyword} />}
  </section>
}

function NearbyPostResults({ request, location, radiusKm, preview, query, grid }: { grid: boolean; request: ApiRequest; location: ExplorePostLocation; radiusKm: number; preview: boolean; query: string }) {
  const trUi = useUiTranslation()

  const [active,setActive]=useState<number|null>(null)
  const requestRef = useLatest(request)
  const [page, setPage] = useState<{ cursor: ExplorePostCursor | null; attempt: number }>({ cursor: null, attempt: 0 })
  const [result, setResult] = useState<{ posts: ExplorePost[]; attempt: number; error: number | null; nextCursor: ExplorePostCursor | null }>({ posts: [], attempt: -1, error: null, nextCursor: null })
  const { cursor, attempt } = page
  const loading = result.attempt !== attempt
  useEffect(() => {
    const controller = new AbortController()
    const load = () => void listExplorePosts(requestRef.current, controller.signal, location, radiusKm, cursor, query).then(
      data => {
        if (controller.signal.aborted) return
        setResult(current => ({
          posts: cursor ? [...current.posts, ...data.posts.filter(post => !current.posts.some(existing => existing.id === post.id))] : data.posts,
          attempt, error: null, nextCursor: data.nextCursor,
        }))
      },
      (error: unknown) => {
        if (!controller.signal.aborted) setResult(current => ({ ...current, attempt, error: error instanceof DiscoveryError ? error.status : 0 }))
      },
    )
    const timer = query && !attempt ? window.setTimeout(load, 250) : undefined
    if (timer === undefined) load()
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [cursor, attempt, requestRef, location, radiusKm, query])

  const posts = preview ? result.posts.slice(0, 3) : result.posts
  return <>
    <div className={'grid min-w-0 items-start gap-ui-3 ' + (grid ? 'grid-cols-2 lg:grid-cols-3' : '')} aria-busy={loading}>
      {posts.map(post => <NearbyPostCard key={post.id} post={post} grid={grid} open={()=>setActive(post.id)} />)}
    </div>
    <DiscoverPostDialog posts={posts} id={active} select={setActive}/>
    {loading ? <DiscoverLoading layout={grid?'posts':'list'} count={posts.length?1:3} label={trUi('discover.postsLoading', { count: radiusKm })}/>
      : result.error !== null ? <div role="alert" className="flex flex-wrap items-center gap-ui-2 rounded-ui-sm border border-destructive/30 bg-destructive/5 p-ui-3 text-destructive">{trUi(discoveryErrorKey(result.error) ?? 'discover.postsFailed')}{result.error ? ' (' + result.error + ')' : ''} <Button variant="secondary" size="sm" onClick={() => setPage(current => ({ ...current, attempt: current.attempt + 1 }))}>{trUi("common.retry")}</Button></div>
      : posts.length === 0 ? <p className="rounded-ui-lg border border-border bg-card p-ui-4 text-center text-ui-label leading-relaxed">{query ? trUi('common.noMatching') : trUi('discover.postsEmpty', { count: radiusKm })}</p>
      : null}
    {!loading && result.error === null && !preview && result.nextCursor ? <Button variant="outline" className="min-h-control-touch w-full" onClick={() => setPage(current => ({ cursor: result.nextCursor, attempt: current.attempt + 1 }))}>{trUi("discover.loadPosts")}</Button> : null}
  </>
}

function NearbyPostCard({ post, grid, open }: { post: ExplorePost; grid: boolean; open:()=>void }) {
  const trUi = useUiTranslation()

  const locale = useUiLocale()
  const navigate = useNavigate()
  const extras = parsePostExtras(post.content)
  const postPath = feedPostPath(post.id, post.author)
  const profilePath = (username: string) => '/users/' + encodeURIComponent(username)

  if (grid) return <article className="grid min-w-0 gap-2 overflow-hidden rounded-ui-lg border border-border bg-card shadow-ui-sm">
    {!!post.attachments?.length && <div className="explore-post-media min-w-0 overflow-hidden bg-muted">
      <MediaAttachmentsView items={post.attachments.slice(0,1)} onImageClick={open} />
    </div>}
    <button type="button" onClick={open} className="grid border-0 bg-card text-left min-h-control-touch min-w-0 gap-2 p-3 text-foreground no-underline hover:bg-accent">
      <strong className="truncate text-ui-label">{post.authorDisplayName || post.author}</strong>
      <span className="line-clamp-3 wrap-anywhere text-ui-label">{extras.caption || trUi('discover.viewPost')}</span>
      <span className="flex items-center gap-1 text-ui-caption text-primary"><MapPin size={14} />{distanceLabel(post.distanceMeters,trUi,locale)}</span>
    </button>
    <Link className="px-3 pb-3 text-ui-caption text-primary" to={postPath}>{trUi('discover.viewPost')}</Link>
  </article>

  return <article className="grid min-w-0 gap-ui-3 overflow-hidden rounded-ui-lg border border-border bg-card p-ui-4 shadow-ui-sm">
    <header className="flex min-w-0 flex-wrap items-center gap-ui-3">
      <Link to={profilePath(post.author)} aria-label={trUi('common.ui.viewProfileNamed', { v1: post.authorDisplayName || post.author })} className="shrink-0 rounded-full focus-visible:ring-2 focus-visible:ring-ring">
        <UserAvatar name={post.authorDisplayName || post.author} username={post.author} className="avatar size-10 shrink-0" />
      </Link>
      <div className="grid min-w-0 flex-1 gap-1">
        <Link className="truncate text-ui-body font-semibold text-foreground no-underline hover:underline" to={profilePath(post.author)}>{post.authorDisplayName || post.author}</Link>
        <span className="flex items-center gap-1 text-ui-caption text-muted-foreground"><Globe size={13} aria-hidden="true" />{trUi("common.public")}</span>
      </div>
      <span className="inline-flex max-w-full shrink-0 items-center gap-1 rounded-full bg-secondary px-ui-2 py-1 text-ui-caption font-semibold text-primary"><MapPin size={14} aria-hidden="true" />{distanceLabel(post.distanceMeters, trUi, locale)}</span>
    </header>
    <div className="grid min-w-0 gap-ui-2">
      {post.place?.name && !extras.location && <span className="text-ui-label text-primary">{post.place.name}</span>}
      {!!post.topics?.length && <span className="text-ui-caption text-muted-foreground">{post.topics.map(topic => '#' + topic).join(' ')}</span>}
      <PostExtrasView extras={extras} onAuthorOpen={username => navigate(profilePath(username))} />
      {extras.caption && <div className="line-clamp-5 whitespace-pre-wrap wrap-anywhere text-ui-body leading-relaxed text-foreground">{extras.caption}</div>}
    </div>
    {!!post.attachments?.length && <div className="explore-post-media explore-post-media-nearby min-w-0 overflow-hidden rounded-ui-md bg-muted">
      <MediaAttachmentsView items={post.attachments} onImageClick={open} />
    </div>}
    <div className="flex flex-wrap items-center gap-2 border-t border-border-subtle pt-ui-2">
      <span className="inline-flex items-center gap-1 text-ui-caption"><Heart size={15} fill={post.liked ? 'currentColor' : 'none'} aria-hidden="true" />{formatUiNumber(post.likes ?? 0, locale)}</span>
      <span className="inline-flex items-center gap-1 text-ui-caption"><MessageCircle size={15} aria-hidden="true" />{formatUiNumber(post.commentCount ?? 0, locale)}</span>
      <Button variant="secondary" className="min-h-control-touch" onClick={open}>{trUi('discover.previewPost')}</Button>
      <Button asChild variant="ghost" className="min-h-control-touch text-muted-foreground hover:text-primary">
        <Link to={postPath} className="no-underline" >{trUi('discover.viewPost')} <ArrowRight size={17} aria-hidden="true" /></Link>
      </Button>
    </div>
  </article>
}
