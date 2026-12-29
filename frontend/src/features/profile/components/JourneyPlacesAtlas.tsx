import { useState, type ReactNode } from 'react'
import { Bookmark, CircleCheck, Map as MapIcon, MapPin, Star } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { PassportAtlas } from './JourneyAtlas'
import { journeyEvents } from './JourneyHighlights'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import VietnamTileMap from './VietnamTileMap'
import { samplePhoto } from '../utils/samplePhoto'

type Props = {
  passport: TravelPassportState
  privateData: TravelPrivateState
  photosFor?: (destination: string) => TravelMedia[]
  onCheckIn: () => void
  onFind: (name: string) => void
  planAction?: (destination: string) => ReactNode
}

export default function JourneyPlacesAtlas({ passport, privateData, photosFor, onCheckIn, onFind, planAction }: Props) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [country, setCountry] = useState('VN')
  const [code, setCode] = useState<string | null>(null)
  const names = new Intl.DisplayNames([locale], { type: 'region' })
  const visits = new Map(journeyEvents(passport, locale).map(visit => [visit.code, visit]))
  const provinces = passport.catalog?.provinces ?? []
  const countries = [
    ...(provinces.length ? ['VN'] : []),
    ...(passport.data?.countries ?? []).map(visit => visit.code).filter(value => /^[A-Z]{2}$/.test(value) && value !== 'VN'),
  ]
  const active = countries.includes(country) ? country : countries[0]
  if (!active) return null
  const vietnam = active === 'VN'
  const selected = vietnam
    ? provinces.find(province => province.code === code) ?? provinces.find(province => visits.has(province.code)) ?? provinces[0]
    : { code: active, name: names.of(active) ?? active }
  const visit = visits.get(selected.code)
  const saved = privateData.wishes.includes(selected.code)
  const photos = photosFor?.(selected.name) ?? []
  const count = provinces.filter(province => visits.has(province.code)).length

  return <section aria-label={t('profile.travelMapWorld')} className="@container min-w-0 rounded-ui-xl bg-blue-950 p-4 text-white @xl:p-6">
    <div className="grid min-w-0 items-start gap-5 @3xl:grid-cols-[minmax(0,1.35fr)_minmax(0,1fr)]">
      <div className="grid min-w-0 gap-4">
        <div role="group" aria-label={t('profile.visitedCountries')} className="flex flex-wrap gap-2">
          {countries.map(value => <button key={value} type="button" aria-pressed={active === value} onClick={() => setCountry(value)}
            className={cn('min-h-9 cursor-pointer rounded-full border border-solid px-4 focus-visible:outline-2 focus-visible:outline-white', active === value ? 'border-white bg-white text-blue-950' : 'border-white/20 bg-transparent text-blue-100 hover:bg-white/10')}>
            <span className="text-ui-label font-semibold">{names.of(value)}</span>
          </button>)}
        </div>
        {vietnam && <>
          <div className="grid gap-2">
            <p className="m-0 flex flex-wrap items-baseline gap-2">
              <strong className="text-5xl font-bold tabular-nums">{formatUiNumber(count, locale)}</strong>
              <span className="text-ui-label text-blue-100">/ {formatUiNumber(provinces.length, locale)} {t('profile.visitedProvinces')}</span>
            </p>
            <progress aria-label={t('profile.visitedProvinces')} value={count} max={provinces.length} className="h-1.5 w-full accent-amber-300" />
          </div>
          <VietnamTileMap provinces={provinces} visited={new Set(visits.keys())} wished={privateData.wishes} selected={selected.code}
            photoFor={name => photosFor?.(name)[0]?.url ?? samplePhoto(name)?.src} onSelect={setCode} />
        </>}
      </div>
      <article className="grid min-w-0 gap-3 rounded-ui-xl bg-card p-2.5 pb-4 text-foreground">
        <div className="relative isolate flex aspect-5/3 min-h-48 items-end overflow-hidden rounded-ui-lg p-4 text-white">
          <TravelCover dark src={photos[0]?.url} destination={selected.name} className="absolute inset-0 -z-20 size-full" />
          <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
          <h3 className="m-0 text-2xl font-bold text-white wrap-anywhere">{selected.name}</h3>
          <TravelPhotoOpener items={photos} className="absolute end-3 top-3" />
        </div>
        <p className="m-0 flex flex-wrap items-center gap-x-3 gap-y-1 px-2 text-ui-caption text-muted-foreground">
          <span className="flex items-center gap-1"><CircleCheck size={14} aria-hidden="true" />
            {visit && Number.isFinite(Date.parse(visit.firstVisitedAt))
              ? t('profile.travelFirstRecorded', { date: formatUiDate(visit.firstVisitedAt, locale, { dateStyle: 'medium' }) })
              : t(visit ? 'profile.travelVisited' : saved ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded')}
          </span>
          <span className="flex items-center gap-1"><Star size={14} aria-hidden="true" />{t('profile.placeNoRating')}</span>
        </p>
        <div className="flex flex-wrap gap-2 px-2">
          <Button onClick={onCheckIn}><MapPin />{t('profile.travelCheckIn')}</Button>
          {!visit && <Button variant="outline" aria-pressed={saved} disabled={!privateData.writable} onClick={() => void privateData.mutate({ kind: 'wish', code: selected.code, saved: !saved })}>
            <Bookmark className={cn(saved && 'fill-current')} />{t('profile.travelWish')}
          </Button>}
          {planAction?.(selected.name)}
          <Dialog>
            <DialogTrigger asChild><Button variant="outline"><MapIcon />{t('profile.previewMap')}</Button></DialogTrigger>
            <DialogContent className="max-w-6xl" aria-describedby={undefined}>
              <DialogTitle>{t('profile.footprint')}</DialogTitle>
              <PassportAtlas passport={passport} onOpen={onFind} />
            </DialogContent>
          </Dialog>
        </div>
        {privateData.error && <p role="alert" className="m-0 px-2 text-ui-label">{t('profile.travelSaveError')}</p>}
      </article>
    </div>
  </section>
}
