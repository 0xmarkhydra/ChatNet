import { MapPinned } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'
import ProfileFootprintMap from './ProfileFootprintMap'
import { Button } from '@/shared/ui/button'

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
    {entries.length > 0 && <ul className="grid list-none gap-2 p-0">{entries.map(({ post, label }) =>
      <li key={post.id}><button type="button" onClick={() => onOpen(post)} className="min-h-11 w-full rounded-ui-md bg-accent px-4 py-2 text-start font-semibold wrap-anywhere hover:underline focus-visible:outline-2">{label}</button></li>)}</ul>}
    {busy && pins.length > 0 && <div role="status" aria-busy="true" aria-label={t('profile.travelPlaces')}><div aria-hidden="true" className="h-12 rounded-ui-md bg-accent motion-safe:animate-pulse" /></div>}
    {error && <div role="status"><p>{error}</p><Button onClick={onRetry}>{t('common.retry')}</Button></div>}
    {!error && !busy && entries.length === 0 && <p className="text-muted-foreground">{t('profile.travelEmpty')}</p>}
    {more && !error && <Button disabled={busy} onClick={onMore}>{t('profile.loadOlderPosts')}</Button>}
  </section>
}