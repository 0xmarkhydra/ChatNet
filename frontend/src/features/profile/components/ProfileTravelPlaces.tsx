import { MapPinned, ArrowUpRight, Images, Film, ImageOff, LayoutGrid, List } from 'lucide-react'
import { cn } from '@/shared/lib/utils'
import { Fragment, useState, type ReactNode } from 'react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import ProfileFootprintMap from './ProfileFootprintMap'
import { Button } from '@/shared/ui/button'
import TravelCover from './TravelCover'
import { checkInEntries } from '../utils/travelEntries'
import { TravelMemoryAction } from './TravelMemoryDialog'
import type { useTravelAlbum } from '../hooks/useTravelAlbum'
import { JourneyCardsSkeleton, JourneyLoading } from './JourneyLoading'
import TravelMediaViewer from './TravelMediaViewer'

function MemoryThumbnail({url,kind,label}:{url:string;kind:'image'|'video';label:string}) {
  const [failedUrl,setFailedUrl]=useState<string|null>(null)
  if(failedUrl===url)return <span className="grid size-full place-items-center bg-muted text-muted-foreground"><ImageOff size={24} aria-hidden="true"/></span>
  return kind==='image'
    ? <img src={url} alt={label} loading="lazy" decoding="async" onError={()=>setFailedUrl(url)} className="size-full object-cover transition-transform duration-300 group-hover:scale-105 motion-reduce:transform-none"/>
    : <><video src={url} preload="metadata" muted onError={()=>setFailedUrl(url)} className="size-full object-cover"/><span className="absolute bottom-2 right-2 grid size-8 place-items-center rounded-full bg-slate-900/70 text-white"><Film size={16} aria-hidden="true"/></span></>
}

const MONTHS_PER_STEP = 4

type LocalAlbum = ReturnType<typeof useTravelAlbum>
type MemoryGalleryProps = {
  localAlbum?:LocalAlbum
  tabs?: ReactNode
  entries: ReturnType<typeof checkInEntries>
  compact: boolean
  busy: boolean
  error: string
  onOpen: (post: Post) => void
}

function MemoryGallery({ localAlbum, tabs, entries, compact, busy, error, onOpen }: MemoryGalleryProps) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [filter, setFilter] = useState<'all' | 'image' | 'video'>('all')
  const [place, setPlace] = useState('')
  const [listView, setListView] = useState(false)
  const showList = !compact && listView
  const [selected, setSelected] = useState<string | null>(null)
  const [months, setMonths] = useState(MONTHS_PER_STEP)

  const checkins = entries.flatMap(({ post, label, media: attachments }) =>
    attachments.flatMap((attachment, index) => {
      const url = attachment.url?.trim()
      if (!url || (attachment.kind !== 'image' && attachment.kind !== 'video')) return []
      return [{
        key: JSON.stringify([post.id, attachment.id ?? attachment.storageRef ?? index, index, url]),
        post,
        createdAt: post.createdAt,
        label,
        item: { ...attachment, url, name: attachment.name || label },
      }]
    }),
  )
  const media = [...(localAlbum?.items ?? []),...checkins].sort((a, b) => (b.createdAt ?? '').localeCompare(a.createdAt ?? ''))
  const places = [...new Set(media.map(({ label }) => label))].sort((a, b) => a.localeCompare(b, locale))
  const effectivePlace = places.includes(place) ? place : ''
  const atPlace = media.filter(({ label }) => !effectivePlace || label === effectivePlace)
  const visible = atPlace.filter(({ item }) => filter === 'all' || item.kind === filter)
  const activeIndex = visible.findIndex(({ key }) => key === selected)
  // Never keep a snapshot of media after its parent post becomes hidden or is deleted.
  if (selected !== null && activeIndex === -1) setSelected(null)

  const groups = new Map<string, typeof visible>()
  for (const item of visible) {
    const month = item.createdAt?.slice(0, 7) ?? ''
    groups.set(month, [...(groups.get(month) ?? []), item])
  }
  const actions = ({ key, post, label, item }: (typeof media)[number]) => <>
    {!post && key.startsWith('device:') && localAlbum && !localAlbum.unavailable && <TravelMemoryAction sync id={key} name={item.name} remove={localAlbum.syncDevice}/>}
    {!post && localAlbum && <TravelMemoryAction id={key} name={item.name} remove={localAlbum.remove}/>}
    {post && <Button type="button" variant="secondary" size="icon" className="absolute end-2 top-2 rounded-full"
      aria-label={t('profile.travelOpenPost') + ' · ' + label} onClick={() => onOpen(post)}>
      <ArrowUpRight size={16} />
    </Button>}
  </>

  return <>
    {!compact && (
      <div className="flex flex-wrap items-center gap-2">
        {tabs && <div className="me-auto">{tabs}</div>}
        <div className={cn('flex flex-wrap gap-2', !tabs && 'me-auto')}>
          {(['all', 'image', 'video'] as const).map(kind => (
            <Button key={kind} className={filter===kind?"rounded-full text-primary":"rounded-full"} size="sm" variant={filter === kind ? 'secondary' : 'outline'}
              aria-pressed={filter === kind} onClick={() => { setSelected(null); setFilter(kind) }}>
              {t(kind === 'all' ? 'profile.travelFilterAll' : kind === 'image' ? 'profile.travelFilterPhotos' : 'profile.travelFilterVideos')}
              <span className="text-ui-caption tabular-nums text-muted-foreground">
                {formatUiNumber(atPlace.filter(({ item }) => kind === 'all' || item.kind === kind).length, locale)}
              </span>
            </Button>
          ))}
        </div>
        <select aria-label={t('common.location')} value={effectivePlace}
          onChange={event => { setSelected(null); setPlace(event.target.value) }}
          className="h-9 min-w-0 max-w-full rounded-ui-md border border-border-subtle bg-card px-3 text-ui-label text-foreground">
          <option value="">{t('profile.travelFilterAll')} · {t('profile.travelPlaces')}</option>
          {places.map(label => <option key={label} value={label}>{label}</option>)}
        </select>
        <Button size="icon" variant={showList ? 'secondary' : 'outline'} aria-label={t('profile.previewChangeLayout')} title={t('profile.previewChangeLayout')} aria-pressed={showList} onClick={() => setListView(value => !value)}>{showList ? <LayoutGrid/> : <List/>}</Button>
      </div>
    )}
    {visible.length === 0 && (busy || localAlbum?.loading) && <JourneyLoading><JourneyCardsSkeleton kind="memories" count={compact ? 3 : 6}/></JourneyLoading>}
    {visible.length > 0 && !compact && !showList && <div className="@container grid min-w-0">
      {[...groups].slice(0, months).map(([month, items], index, list) => {
        const year = month.slice(0, 4)
        return <Fragment key={month}>
          {year !== list[index - 1]?.[0].slice(0, 4) && <h3 className="m-0 pb-2 text-ui-section font-bold tabular-nums">{year}</h3>}
          <section className="grid min-w-0 gap-3 @xl:grid-cols-[8rem_minmax(0,1fr)]">
            <div className="relative border-0 border-s-2 border-solid border-primary/15 ps-4 pb-3">
              <span aria-hidden="true" className="absolute -start-1.5 top-1.5 size-2.5 rounded-full bg-primary ring-4 ring-primary/10" />
              <h4 className="m-0 text-ui-body font-bold">{formatUiDate(month + '-01', locale, { month: 'long', timeZone: 'UTC' })}</h4>
              <p className="m-0 text-ui-label wrap-anywhere">{[...new Set(items.map(item => item.label))].join(', ')}</p>
              <span className="text-ui-caption text-muted-foreground">{t('profile.memoryCount', { count: items.length })}</span>
            </div>
            <ul className="m-0 grid min-w-0 list-none grid-cols-2 content-start gap-2 p-0 pb-5 @3xl:grid-cols-4">
              {items.map(entry => <li key={entry.key} className="min-w-0">
                <article className="relative overflow-hidden rounded-ui-lg">
                  <button type="button" aria-label={t('common.ui.viewMedia') + ' · ' + entry.label} title={entry.label} onClick={() => setSelected(entry.key)}
                    className="group relative block aspect-[4/3] w-full cursor-pointer overflow-hidden border-0 bg-muted p-0 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-primary">
                    <MemoryThumbnail url={entry.item.url} kind={entry.item.kind === 'video' ? 'video' : 'image'} label={entry.label} />
                  </button>
                  {actions(entry)}
                </article>
              </li>)}
            </ul>
          </section>
        </Fragment>
      })}
      {groups.size > months && <Button variant="outline" className="justify-self-center" onClick={() => setMonths(value => value + MONTHS_PER_STEP)}>
        {t('profile.memoryShowMore', { count: groups.size - months })}
      </Button>}
    </div>}
    {visible.length > 0 && (compact || showList) && (
      <div className={compact ? cn('grid grid-cols-2 gap-3', visible.length === 3 ? '@preview-trio:grid-cols-3' : visible.length > 3 && '@preview-trio:grid-cols-4') : 'grid gap-2'}>
        {(compact ? visible.slice(0, 4) : visible).map((entry) => {
          const { key, label, item, createdAt } = entry
          const single = showList || visible.length === 1
          return <article key={key} className="relative min-w-0 overflow-hidden rounded-ui-xl bg-card">
            <button type="button" aria-label={t('common.ui.viewMedia') + ' · ' + label}
              onClick={() => setSelected(key)}
              className={`group relative w-full ${single ? 'flex h-28 items-center gap-3 pe-14 text-start sm:h-36' : visible.length === 2 ? 'block aspect-[2/1]' : 'block aspect-[4/3]'} min-w-0 overflow-hidden rounded-ui-md border-0 bg-muted p-0 cursor-pointer focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-primary`}>
              <span className={single ? 'relative h-full w-[35%] max-w-48 shrink-0' : 'block size-full'}>
                <MemoryThumbnail url={item.url} kind={item.kind === 'video' ? 'video' : 'image'} label={label} />
              </span>
              {single ? (
                <span className="grid min-w-0 flex-1 gap-2 text-foreground">
                  <strong className="truncate text-ui-section">{label}</strong>
                  <time className="text-ui-caption text-muted-foreground" dateTime={createdAt}>{formatUiDate(createdAt, locale, { dateStyle: 'long' })}</time>
                  <Images className="text-primary" size={18} />
                </span>
              ) : (
                <span className="absolute inset-x-0 bottom-0 grid gap-1 bg-linear-to-t from-black/80 to-transparent px-4 pb-4 pt-12 text-start text-white">
                  <strong className="truncate text-ui-body font-bold">{label}</strong>
                </span>
              )}
            </button>
            {!compact && actions(entry)}
          </article>
        })}
      </div>
    )}
    {!busy && !error && !localAlbum?.loading && (compact || !localAlbum?.error) && visible.length === 0 && (
      <div className="flex flex-wrap items-center gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-5">
        <div className="relative grid h-20 w-28 shrink-0 place-items-center overflow-hidden rounded-ui-md">
          <TravelCover className="absolute inset-0 size-full" />
          <span className="relative grid size-9 place-items-center rounded-full bg-white/90 text-slate-700"><Images size={19} /></span>
        </div>
        <p className="m-0 text-ui-label text-muted-foreground">{t(media.length ? 'profile.travelNoResults' : localAlbum ? 'profile.albumEmpty' : 'profile.travelNoMedia')}</p>
      </div>
    )}
    {activeIndex >= 0 && <TravelMediaViewer items={visible.map(({ item, label, createdAt }) => ({ ...item, location: label, date: createdAt }))} activeIndex={activeIndex}
      onChange={index => setSelected(visible[index]?.key ?? null)} onClose={() => setSelected(null)} />}
  </>
}

type Props = {
  localAlbum?:LocalAlbum
  /** Album switcher shown on the filter row of the full gallery. */
  tabs?: ReactNode
  showMap?: boolean
  publicOnly?: boolean
  gallery?:boolean
  compact?:boolean
  action?:ReactNode
  posts: Post[]
  busy: boolean
  error: string
  more: boolean
  onRetry: () => void
  onMore: () => void
  onOpen: (post: Post) => void
}

export default function ProfileTravelPlaces({ localAlbum, posts, busy, error, more, onRetry, onMore, onOpen, showMap = true, publicOnly=false, gallery=false, compact=false, action, tabs }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  // Only intentional check-ins, never the publishing device's GPS location.
  const entries = checkInEntries(posts, publicOnly)
  const pins = Array.from(new Map(entries.flatMap(({ pin }) =>
    pin ? [[`${pin.latitude},${pin.longitude}`, pin] as const] : [],
  )).values())
  const album = gallery && !compact && !showMap
  return <section className={album ? 'grid min-w-0 content-start gap-4' : 'grid min-w-0 content-start gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-3.5 shadow-ui-sm'}>
    <header className="flex min-w-0 flex-wrap items-center justify-between gap-2"><div className="flex min-w-0 items-center gap-2">
      {album?null:gallery?<Images size={22} className="shrink-0 text-violet-600"/>:<MapPinned size={22} className="shrink-0 text-primary"/>}
      <h2 className={album ? "m-0 text-ui-display! font-bold" : "m-0 text-ui-section font-bold"}>{t(compact && gallery ? "profile.previewRecentMemories" : gallery?'profile.travelMemories':showMap ? 'profile.footprint' : 'profile.travelLoadedCheckins')}</h2></div>{action}</header>
    {showMap && (pins.length > 0 || (!busy && !error) ? <ProfileFootprintMap pins={pins} /> : (
      <div role={busy ? 'status' : undefined} aria-busy={busy} aria-label={busy ? t('profile.travelPlaces') : undefined}>
        <div aria-hidden="true" className={`aspect-[2.2] w-full rounded-ui-lg bg-accent ${busy ? 'motion-safe:animate-pulse' : ''}`} />
      </div>
    ))}
    {gallery && !compact && !publicOnly && localAlbum?.error && <div role="alert">{t(localAlbum.unavailable?'profile.albumUnavailable':'profile.travelSaveError')} <Button variant="outline" onClick={localAlbum.reload}>{t('common.retry')}</Button></div>}
    {gallery && <MemoryGallery tabs={tabs} localAlbum={publicOnly ? undefined : localAlbum} key={String(publicOnly)} entries={entries} compact={compact} busy={busy} error={error} onOpen={onOpen} />}
    {gallery && !compact && !publicOnly && localAlbum?.more && <Button variant="outline" disabled={localAlbum.loading} onClick={()=>void localAlbum.more?.()}>{t('profile.albumMore')}</Button>}
    {!gallery&&entries.length>0&&<ul className="m-0 grid min-w-0 list-none grid-flow-col auto-cols-[min(72%,190px)] gap-3 overflow-x-auto snap-x snap-proximity overscroll-x-contain p-0 pb-1 [scrollbar-width:none]">{entries.map(({post,label})=>{
      const image=post.attachments?.find(item=>item.kind==='image'&&Boolean(item.url?.trim()))
      return <li key={post.id} className="min-w-0 snap-start"><button type="button" onClick={()=>onOpen(post)} className="group block w-full overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-card p-0 text-start text-foreground cursor-pointer"><div className="relative aspect-[4/3] overflow-hidden">{image?<img src={image.url} alt="" loading="lazy" className="size-full object-cover"/>:<TravelCover destination={label} className="size-full"/>}<span className="absolute bottom-2 right-2 grid size-7 place-items-center rounded-full bg-white/90 text-slate-700"><ArrowUpRight size={14}/></span></div><div className="grid gap-1.5 p-3"><strong className="wrap-anywhere text-ui-body">{label}</strong><time dateTime={post.createdAt} className="text-ui-caption text-muted-foreground">{formatUiDate(post.createdAt,locale,{dateStyle:'medium'})}</time></div></button></li>
    })}</ul>}
    {busy && (entries.length > 0 || !gallery && pins.length > 0) && <div role="status" aria-busy="true" aria-label={t('profile.travelPlaces')}><div aria-hidden="true" className="h-12 rounded-ui-md bg-accent motion-safe:animate-pulse" /></div>}
    {error && <div role="status"><p>{error}</p><Button onClick={onRetry}>{t('common.retry')}</Button></div>}
    {!gallery && !error && !busy && entries.length === 0 && <div className="flex items-center gap-3 rounded-ui-lg bg-muted/30 p-3"><div className="relative grid h-20 w-28 shrink-0 place-items-center overflow-hidden rounded-ui-md"><TravelCover className="absolute inset-0 size-full"/><span className="relative grid size-9 place-items-center rounded-full bg-white/90 text-slate-700"><Images size={19}/></span></div><p className="m-0 text-ui-label text-muted-foreground">{t('profile.travelEmpty')}</p></div>}
    {more && !error && !compact && <Button disabled={busy} onClick={onMore}>{t('profile.loadOlderPosts')}</Button>}
  </section>
}
