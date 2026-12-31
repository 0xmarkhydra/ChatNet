import { lazy, Suspense, useState } from 'react'
import { ChevronRight, Map as MapIcon, Play, Images } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTrigger, DialogTitle } from '@/shared/ui/dialog'
import MediaViewer from '@/shared/ui/MediaViewer'
import type { TravelPassport } from '../api/travelPassport'
import type { MediaAttachment } from '@/shared/utils/media'
import { badgeStyles } from './ProfileTravelCollection'
import JourneyBadgeArt from './JourneyBadgeArt'
import TravelBadgeArt from './TravelBadgeArt'
import { earnedTravelBadges } from '../utils/travelBadgeLevels'

import valley from '@/shared/assets/travel/p4.webp'
import coast from '@/shared/assets/travel/p1.webp'
import street from '@/shared/assets/travel/street.webp'

// Illustrative positions (longitude + 180, 90 - latitude): the boundary snapshot omits both archipelagos.
const islands = [
  { name: 'profile.mapHoangSa', province: '48', label: [292, 74.9], dots: [[291.6, 73.5], [292.3, 73.2], [292.7, 73.7], [291.8, 74], [292.1, 73]] },
  { name: 'profile.mapTruongSa', province: '56', label: [293.4, 83], dots: [[291.9, 81.4], [292.9, 82.1], [293, 80.2], [293.8, 81.1], [294.4, 79.6], [294.2, 78.6], [295, 79.9]] },
] as const

export const MiniMap = lazy(async () => {
  const { default: boundaries } = await import('../assets/travel-boundaries.json')
  return {
    default: function MiniMapView({ visited }: { visited: Set<string> }) {
      const t = useUiTranslation()
      const [x, y] = boundaries.vietnamViewBox.split(' ')
      return (
        <svg viewBox={`${x} ${y} 14.4 17.2`} aria-hidden="true" className="size-full">
          {boundaries.vietnam.map((region) => (
            <path
              key={region.code}
              d={region.path}
              strokeWidth={0.045}
              stroke="white"
              className={visited.has(region.code) ? 'fill-primary' : 'fill-primary/25'}
            />
          ))}
          {islands.map((group) => (
            <g key={group.province} className={visited.has(group.province) ? 'fill-primary' : 'fill-primary/45'}>
              {group.dots.map(([cx, cy]) => <circle key={cx + ',' + cy} cx={cx} cy={cy} r={0.16} />)}
              <text x={group.label[0]} y={group.label[1]} fontSize={0.75} textAnchor="middle" className="fill-muted-foreground">{t(group.name)}</text>
            </g>
          ))}
        </svg>
      )
    },
  }
})
export function JourneyFootprint({ data, open }: { data: TravelPassport; open: () => void }) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const visited = new Set(data.provinces?.map((v) => v.code))
  const metrics = [
    [data.provincesVisited, t('profile.journeyProvinces')],
    [data.countriesCount, t('profile.journeyCountries')],
    [data.tripsCount, t('profile.travelTrips')],
  ] as const
  const map = data.provinces != null
  return (
    <section className="relative order-1 flex min-w-0 flex-col overflow-hidden rounded-ui-xl bg-linear-to-br from-accent/50 to-accent px-4 py-3 @preview-grid:rounded-none @preview-grid:p-5">
      <h2 className="m-0 hidden text-xl font-bold tracking-tight @preview-grid:block">
        {t('profile.journeyMarks')}
      </h2>
      {map && (
        <button
          type="button"
          onClick={open}
          aria-label={t('profile.footprint')}
          className="absolute inset-y-1 end-3 flex w-12 cursor-pointer items-center justify-center border-0 bg-transparent p-0 @preview-grid:inset-y-3 @preview-grid:end-2 @preview-grid:w-[23%]"
        >
          <Suspense fallback={null}>
            <MiniMap visited={visited} />
          </Suspense>
        </button>
      )}
      <button
        type="button"
        onClick={open}
        className="mt-1 hidden cursor-pointer items-center gap-1.5 self-start border-0 bg-transparent p-0 text-ui-caption font-semibold text-primary hover:underline @preview-grid:flex"
      >
        <MapIcon size={16} />
        {t('profile.journeyMap')}
      </button>
      <div className={'flex justify-between gap-1 @preview-grid:mt-4 ' + (map ? 'pe-[20%]' : '')}>
        {metrics.map(
          ([value, label]) =>
            value != null && (
              <span key={label} className="grid min-w-0 gap-0.5">
                <strong className="text-xl leading-tight font-bold tabular-nums @preview-grid:text-2xl">
                  {formatUiNumber(value, locale)}
                </strong>
                <small className="text-ui-caption text-muted-foreground">{label}</small>
              </span>
            ),
        )}
      </div>
    </section>
  )
}
export function JourneyMedals({ data }: { data: TravelPassport }) {
  const t = useUiTranslation()
  const rows = [
    ...earnedTravelBadges(data).map(({ code, level }) => ({
      code: code as string,
      label: t(`profile.badge_${code}`),
      art: (className: string) => <TravelBadgeArt code={code} level={level} className={className} />,
    })),
    ...(data.badges ?? []).flatMap((code) => {
      const item = badgeStyles.get(code)
      if (!item) return []
      return [
        {
          code,
          label: t(item.label),
          art: (className: string) => <JourneyBadgeArt Icon={item.Icon} shape={item.shape} tint={item.tint} earned className={className} />,
        },
      ]
    }),
  ]
  if (!rows.length) return null
  return (
    <section className="order-4 border-t border-border-subtle pt-4 @preview-grid:mx-5 @preview-grid:border-0 @preview-grid:py-5">
      <h2 className="m-0 text-lg font-bold tracking-tight">{t('profile.journeyAwards')}</h2>
      <div className="mt-3 grid grid-cols-3 gap-2">
        {rows.slice(0, 3).map(({ code, label, art }) => (
          <Dialog key={code}>
            <DialogTrigger asChild>
              <button
                type="button"
                className="grid min-w-0 cursor-pointer content-start justify-items-center gap-2 rounded-ui-md border-0 bg-transparent p-0 text-center text-ui-caption text-foreground hover:text-primary"
              >
                {art('w-16')}
                {label}
              </button>
            </DialogTrigger>
            <DialogContent aria-describedby={undefined} className="max-h-[92dvh] overflow-y-auto">
              <DialogTitle>{label}</DialogTitle>
              {art('mx-auto w-40')}
              <div className="grid grid-cols-3 gap-3">
                {rows.map((b) => (
                  <div
                    key={b.code}
                    className="grid content-start justify-items-center text-center text-ui-caption"
                  >
                    {b.art('w-12')}
                    {b.label}
                  </div>
                ))}
              </div>
            </DialogContent>
          </Dialog>
        ))}
      </div>
    </section>
  )
}
export function JourneyRecent({
  data,
  open,
  publicView,
  photo,
}: {
  data: TravelPassport
  open: (id: string) => void
  publicView: boolean
  photo: (destination: string) => string | undefined
}) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  if (!data.trips?.length) return null
  return (
    <section className="order-6 border-t border-border-subtle pt-4 @preview-grid:mx-5 @preview-grid:py-5">
      <h2 className="m-0 text-lg font-bold tracking-tight">{t('profile.journeyRecent')}</h2>
      {data.trips.slice(0, 3).map((trip, i) => (
        <button
          key={trip.id}
          type="button"
          onClick={() => open(trip.id)}
          className="mt-4 flex w-full min-w-0 cursor-pointer items-center gap-3 border-0 bg-transparent p-0 text-start text-foreground hover:text-primary"
        >
          <img
            alt=""
            className="h-14 w-15 rounded-ui-md object-cover"
            loading="lazy"
            src={photo(trip.destination) || [valley, street, coast][i]}
          />
          <span className="grid min-w-0 flex-1 gap-1">
            <strong className="truncate text-ui-body">{trip.title || trip.destination}</strong>
            <small className="text-ui-caption text-muted-foreground">
              {formatUiDate(new Date(trip.startDate + 'T00:00:00Z'), locale, {
                month: 'short',
                year: 'numeric',
                day: publicView ? undefined : 'numeric',
                timeZone: 'UTC',
              })}
            </small>
          </span>
          <ChevronRight size={18} className="text-muted-foreground" />
        </button>
      ))}
    </section>
  )
}

export function JourneyPhotos({
  items,
  more,
  open,
}: {
  items: (MediaAttachment & { url: string })[]
  more: boolean
  open: () => void
}) {
  const [selection, setSelection] = useState<string>()
  const t = useUiTranslation(),
    locale = useUiLocale()
  const index = items.findIndex((item) => item.url === selection)
  if (!items.length) return null
  return (
    <section className="order-3 grid min-w-0 gap-3">
      <div className="flex items-center justify-between">
        <h2 className="m-0 text-lg font-bold tracking-tight @preview-grid:text-[22px]">
          {t('profile.travelMemories')}
        </h2>
        <Button type="button" variant="ghost" className="gap-1 px-0 text-primary" onClick={open}>
          {t('profile.travelViewAll')}
          <ChevronRight size={16} />
        </Button>
      </div>
      <div className="grid grid-cols-4 gap-1.5 @preview-grid:gap-2.5">
        {items.slice(0, 4).map((item, i) => {
          const extra = i === 3 && (more || items.length > 4)
          return (
            <button
              key={item.url + i}
              type="button"
              aria-label={extra ? t('profile.travelViewAll') : item.name || t('profile.travelMemories')}
              onClick={() => (extra ? open() : setSelection(item.url))}
              className="relative aspect-square min-w-0 cursor-pointer overflow-hidden rounded-ui-md border-0 bg-muted p-0 @preview-grid:aspect-[1.16]"
            >
              {item.kind === 'video' ? (
                <>
                  <video
                    src={item.url}
                    muted
                    playsInline
                    preload="metadata"
                    className="size-full object-cover"
                  />
                  <Play className="absolute inset-0 m-auto text-white" />
                </>
              ) : (
                <img alt="" loading="lazy" className="size-full object-cover" src={item.url} />
              )}
              {extra && (
                <span className="absolute inset-0 grid place-items-center bg-slate-950/45 text-lg font-semibold text-white">
                  {more ? <Images /> : '+' + formatUiNumber(items.length - 3, locale)}
                </span>
              )}
            </button>
          )
        })}
      </div>
      {index >= 0 && (
        <MediaViewer
          items={items}
          activeIndex={index}
          onChange={(i) => setSelection(items[i]?.url)}
          onClose={() => setSelection(undefined)}
        />
      )}
    </section>
  )
}
