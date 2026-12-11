import { MapPinned, ArrowUpRight } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'
import ProfileFootprintMap from './ProfileFootprintMap'
import { Button } from '@/shared/ui/button'
import TravelCover from './TravelCover'

type Props = {
  showMap?: boolean
  posts: Post[]
  busy: boolean
  error: string
  more: boolean
  onRetry: () => void
  onMore: () => void
  onOpen: (post: Post) => void
}

export default function ProfileTravelPlaces({ posts, busy, error, more, onRetry, onMore, onOpen, showMap = true }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  // Only intentional check-ins, never the publishing device's GPS location.
  const entries = posts.flatMap(post => {
    const location = post.content ? parsePostExtras(post.content).location : ''
    if (!location) return []
    const pin = parseMapCheckIn(location)
    return [{ post, label: pin?.name ?? location, pin }]
  })
  const pins = Array.from(new Map(entries.flatMap(({ pin }) =>
    pin ? [[`${pin.latitude},${pin.longitude}`, pin] as const] : [],
  )).values())
  return <section className="grid min-w-0 gap-4 rounded-ui-lg border border-border-subtle bg-card p-5">
    <header className="flex items-center gap-3">
      <MapPinned className="size-10 shrink-0 rounded-ui-md bg-accent p-2 text-primary" aria-hidden="true" />
      <h2 className="text-xl font-bold">{t(showMap ? 'profile.footprint' : 'profile.travelLoadedCheckins')}</h2>
    </header>
    {showMap && (pins.length > 0 || (!busy && !error) ? <ProfileFootprintMap pins={pins} /> : (
      <div role={busy ? 'status' : undefined} aria-busy={busy} aria-label={busy ? t('profile.travelPlaces') : undefined}>
        <div aria-hidden="true" className={`aspect-[2.2] w-full rounded-ui-lg bg-accent ${busy ? 'motion-safe:animate-pulse' : ''}`} />
      </div>
    ))}
    {entries.length>0&&<ul className="m-0 grid min-w-0 list-none grid-flow-col auto-cols-[min(72%,190px)] gap-3 overflow-x-auto snap-x snap-proximity overscroll-x-contain p-0 pb-1 [scrollbar-width:none]">{entries.map(({post,label})=>{
      const image=post.attachments?.find(item=>item.kind==='image'&&Boolean(item.url?.trim()))
      return <li key={post.id} className="min-w-0 snap-start"><button type="button" onClick={()=>onOpen(post)} className="group block w-full overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-card p-0 text-start text-foreground cursor-pointer"><div className="relative aspect-[4/3] overflow-hidden">{image?<img src={image.url} alt="" loading="lazy" className="size-full object-cover"/>:<TravelCover destination={label} className="size-full"/>}<span className="absolute bottom-2 right-2 grid size-7 place-items-center rounded-full bg-white/90 text-slate-700"><ArrowUpRight size={14}/></span></div><div className="grid gap-1.5 p-3"><strong className="wrap-anywhere text-ui-body">{label}</strong><time dateTime={post.createdAt} className="text-ui-caption text-muted-foreground">{formatUiDate(post.createdAt,locale,{dateStyle:'medium'})}</time></div></button></li>
    })}</ul>}
    {busy && pins.length > 0 && <div role="status" aria-busy="true" aria-label={t('profile.travelPlaces')}><div aria-hidden="true" className="h-12 rounded-ui-md bg-accent motion-safe:animate-pulse" /></div>}
    {error && <div role="status"><p>{error}</p><Button onClick={onRetry}>{t('common.retry')}</Button></div>}
    {!error && !busy && entries.length === 0 && <p className="text-muted-foreground">{t('profile.travelEmpty')}</p>}
    {more && !error && <Button disabled={busy} onClick={onMore}>{t('profile.loadOlderPosts')}</Button>}
  </section>
}