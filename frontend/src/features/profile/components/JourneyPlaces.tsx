import { useRef, useState } from 'react'
import { Bookmark, ChevronLeft, ChevronRight, Globe2, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { useUiLocale, useUiTranslation, formatUiDate } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { journeyEvents } from './JourneyHighlights'
import TravelCover from './TravelCover'
import ProfileTravelRegions from './ProfileTravelRegions'
import { cn } from '@/shared/lib/utils'
import { Dialog, DialogTrigger, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import boundaries from '../assets/travel-boundaries.json'

export function localValues(key: string): string[] {
  try {
    const values: unknown = JSON.parse(localStorage.getItem(key) ?? '[]')
    return Array.isArray(values) ? values.filter((v) => typeof v === 'string') : []
  } catch {
    return []
  }
}
export function matches(value: string, query: string) {
  const clean = (s: string) =>
    s
      .normalize('NFD')
      .replace(/\p{Diacritic}/gu, '')
      .toLowerCase()
      .replaceAll('đ', 'd')
  return clean(value).includes(clean(query.trim()))
}
export default function JourneyPlaces({
  passport,
  username,
  search,
  onCheckIn,
}: {
  passport: TravelPassportState
  username: string
  search: string
  onCheckIn: () => void
}) {
  const t = useUiTranslation(),
    locale = useUiLocale(),
    rail = useRef<HTMLDivElement>(null)
  const storage = 'travel:wish:' + username
  const [saved, setSaved] = useState(() => localValues(storage))
  const [error, setError] = useState(false)
  const [region, setRegion] = useState(0),
    [filter, setFilter] = useState(search ? 2 : 0)
  const visits = journeyEvents(passport, locale)
  const names = new Intl.DisplayNames([locale], { type: 'region' })
  const seen = new Map(visits.map((v) => [v.code, v]))
  const list = new Map(visits.map((v) => [v.code, { code: v.code, label: v.label, world: v.world }]))
  for (const p of passport.catalog?.provinces ?? [])
    list.set(p.code, { code: p.code, label: p.name, world: false })
  for (const { code } of boundaries.world)
    if (/^[A-Z]{2}$/.test(code) && code !== 'VN')
      list.set(code, { code, label: names.of(code) ?? code, world: true })
  const options = [...list.values()].filter(
    (v) => region === 0 || (region === 1 ? !v.world : v.world && v.code !== 'VN'),
  )
  const shown = options.filter(
    (v) =>
      (filter === 0 ? seen.has(v.code) : filter === 1 ? saved.includes(v.code) && !seen.has(v.code) : true) &&
      matches(v.label, search),
  )
  function toggle(code: string) {
    const next = saved.includes(code) ? saved.filter((v) => v !== code) : [...saved, code]
    try {
      localStorage.setItem(storage, JSON.stringify(next))
      setSaved(next)
      setError(false)
    } catch {
      setError(true)
    }
  }
  const scroll = (d: number) =>
    rail.current?.scrollBy({
      left: d * (rail.current.firstElementChild?.clientWidth ?? 250) + d * 12,
      behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth',
    })
  return (
    <div className="grid min-w-0 gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap gap-1">
          {(['profile.travelFilterAll', 'profile.travelMapVietnam', 'profile.travelAbroad'] as const).map(
            (key, j) => (
              <Button
                key={key}
                variant={region === j ? 'secondary' : 'ghost'}
                aria-pressed={region === j}
                onClick={() => setRegion(j)}
              >
                {t(key)}
              </Button>
            ),
          )}
        </div>
        <Dialog>
          <DialogTrigger asChild>
            <Button variant="outline">
              <Globe2 />
              {t('profile.footprint')}
            </Button>
          </DialogTrigger>
          <DialogContent className="max-w-6xl pt-14" aria-describedby={undefined}>
            <DialogTitle className="sr-only">{t('profile.footprint')}</DialogTitle>
            <ProfileTravelRegions passport={passport} layout="places" />
          </DialogContent>
        </Dialog>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2 rounded-ui-lg bg-card p-2">
        <div className="flex flex-wrap gap-1">
          {(['profile.travelVisited', 'profile.travelWish', 'profile.travelFilterAll'] as const).map((key, j) => (
            <Button
              key={key}
              size="sm"
              variant={filter === j ? 'default' : 'ghost'}
              aria-pressed={filter === j}
              onClick={() => setFilter(j)}
            >
              {j === 1 && <Bookmark />}
              {t(key)}
            </Button>
          ))}
        </div>
        <div className="flex">
          <Button
            variant="ghost"
            size="icon"
            aria-label={t('profile.travelPreviousPlaces')}
            onClick={() => scroll(-1)}
          >
            <ChevronLeft />
          </Button>
          <Button variant="ghost" size="icon" aria-label={t('profile.travelNextPlaces')} onClick={() => scroll(1)}>
            <ChevronRight />
          </Button>
        </div>
      </div>
      {error && <p role="alert">{t('profile.travelSaveError')}</p>}
      <small className="text-muted-foreground">{t('profile.travelWish')} � {t('profile.travelLocal')}</small>
      <div
        key={region + ':' + filter + ':' + search}
        ref={rail}
        className="grid min-w-0 snap-x snap-mandatory auto-cols-[85%] grid-flow-col gap-3 overflow-x-auto pb-3 @min-[540px]:auto-cols-[calc(50%-6px)] @min-[880px]:auto-cols-[calc((100%-24px)/3)]"
      >
        {shown.map(({ code, label, world }) => {
          const visit = seen.get(code),
            savedHere = saved.includes(code)
          return (
            <article
              key={code}
              className="relative min-w-0 snap-start overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card"
            >
              <div className="relative isolate flex min-h-52 items-end p-4 text-white">
                <TravelCover destination={label} className="absolute inset-0 -z-20 size-full" />
                <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
                <div>
                  <h3 className="m-0 text-xl font-bold">{label}</h3>
                  <span className="flex items-center gap-2 text-ui-caption">
                    {world ? <Globe2 size={15} /> : <MapPin size={15} />}
                    {t(world ? 'profile.travelMapWorld' : 'profile.travelMapVietnam')}
                  </span>
                </div>
                {!visit && (
                  <Button
                    variant="secondary"
                    size="icon"
                    className="absolute end-3 top-3 rounded-full text-primary"
                    aria-label={t('profile.travelWish') + ' · ' + label}
                    aria-pressed={savedHere}
                    onClick={() => toggle(code)}
                  >
                    <Bookmark className={cn(savedHere && 'fill-current')} />
                  </Button>
                )}
              </div>
              <div className="flex min-h-16 flex-wrap items-center justify-between gap-2 px-4 py-2 text-ui-caption text-muted-foreground">
                {visit && Number.isFinite(Date.parse(visit.firstVisitedAt))
                  ? t('profile.travelFirstRecorded', {
                      date: formatUiDate(visit.firstVisitedAt, locale, { dateStyle: 'medium' }),
                    })
                  : t(savedHere ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded')}
                <Button size="sm" variant="ghost" className="text-primary" onClick={onCheckIn}>
                  {t('profile.travelCheckIn')}
                </Button>
              </div>
            </article>
          )
        })}
      </div>
      {!shown.length && (
        <div className="grid justify-items-center gap-2 rounded-ui-xl bg-card p-6">
          <span>{t('profile.travelNoResults')}</span>
          <Button
            variant="outline"
            onClick={() => {
              setRegion(0)
              setFilter(2)
            }}
          >
            {t('profile.travelViewAll')}
          </Button>
        </div>
      )}
    </div>
  )
}
