import { useUiTranslation } from '@/shared/i18n/locale'
import type { ReactNode } from 'react'
import { ArrowRight, ArrowUpRight, CalendarDays } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import sample from './sample.json'
import JourneyAtlas from '../JourneyAtlas'
const assets = import.meta.glob<string>('./images/*', { eager: true, query: '?url', import: 'default' })
const landscapes = import.meta.glob<string>('/src/shared/assets/travel/*.webp', { eager: true, query: '?url', import: 'default' })
export const date = (s: string) => s.split('-').reverse().join('/')
export const card = 'rounded-preview-card border border-solid border-border-subtle bg-card shadow-ui-sm'
export const field =
  'min-w-0 rounded-xl border border-solid border-border-subtle bg-muted px-3 py-2.5 text-foreground'
export function Art({ pic, className }: { pic: string; className: string }) {
  return (
    <img
      className={className}
      alt=""
      src={pic.startsWith('data:') ? pic : (
        landscapes['/src/shared/assets/travel/' + pic + '.webp'] ??
        assets['./images/' + pic + (pic.startsWith('seal') ? '.svg' : '.webp')]
      )}
    />
  )
}
export function Face({ pic }: { pic: string }) {
  return <Art pic={pic} className="size-10 rounded-full object-cover" />
}
export function Faces({ ids }: { ids: number[] }) {
  return (
    <span className="flex -space-x-2">
      {['me', ...ids.map((i) => 'a' + i)].map((pic) => (
        <Art key={pic} pic={pic} className="size-8 rounded-full border-2 border-solid border-card object-cover" />
      ))}
    </span>
  )
}
export function Row({ children }: { children: ReactNode }) {
  return <div className="flex min-w-0 flex-wrap items-center justify-between gap-2">{children}</div>
}
export function Panel({ children, title, action }: { children: ReactNode; title: string; action: ReactNode }) {
  return (
    <section className={cn(card, 'grid min-w-0 content-start gap-3 p-4')}>
      <Row>
        <strong className="text-lg">{title}</strong>
        {action}
      </Row>
      {children}
    </section>
  )
}
export function LinkButton({ children, onClick }: { children: ReactNode; onClick: () => void }) {
  return (
    <Button variant="ghost" size="sm" onClick={onClick} className="px-1 text-primary hover:text-primary">
      {children}
    </Button>
  )
}
export function Filters({
  options,
  value,
  change,
}: {
  options: string[]
  value: number
  change: (i: number) => void
}) {
  return (
    <div className="flex flex-wrap gap-1">
      {options.map((s, i) => (
        <Button
          key={i}
          variant="ghost"
          aria-pressed={value === i}
          className={cn('text-muted-foreground', value === i && 'bg-primary/10 text-primary')}
          onClick={() => change(i)}
        >
          {s}
        </Button>
      ))}
    </div>
  )
}
export function Photo({
  pic,
  label,
  onClick,
  video,
}: {
  pic: string
  label: string
  onClick: () => void
  video?: boolean
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="group relative h-40 min-w-0 cursor-pointer overflow-hidden rounded-xl border-0 bg-muted p-0"
    >
      {video ? (
        <video muted src={pic} className="size-full object-cover" />
      ) : (
        <Art pic={pic} className="size-full object-cover transition-transform group-hover:scale-105" />
      )}
      <span className="absolute bottom-3 start-2 max-w-[90%] truncate rounded-lg bg-black/55 px-2 py-1 text-xs font-semibold text-white backdrop-blur-sm">
        {label}
      </span>
    </button>
  )
}
export function RouteCard({
  item,
  index,
  onClick,
}: {
  item: (typeof sample.trips)[number]
  index: number
  onClick: () => void
}) {
  const t = useUiTranslation()
  const activities = item.days.flat().map((s) => s.split(' · ').at(-1))
  const stops =
    activities.length > 4
      ? [
          activities[0],
          activities[Math.floor(activities.length / 3)],
          activities[Math.floor((2 * activities.length) / 3)],
          activities.at(-1),
        ]
      : activities
  return (
    <button
      onClick={onClick}
      className={cn(
        card,
        'grid min-w-0 cursor-pointer overflow-hidden p-0 text-start text-foreground hover:border-primary/40',
        index % 2 ? '@preview-split:grid-cols-[57%_43%]' : '@preview-split:grid-cols-[43%_57%]',
      )}
    >
      <div className={cn('relative min-h-48', index % 2 && '@preview-split:order-last')}>
        <Art pic={item.pic} className="absolute inset-0 size-full object-cover" />
        <span className="absolute bottom-4 start-4 flex items-center gap-2 rounded-xl bg-black/55 px-3 py-2 text-sm text-white">
          <CalendarDays size={16} />
          {date(item.start)} – {date(item.end)}
        </span>
      </div>
      <div className="grid min-w-0 gap-2 p-5">
        <Row>
          <strong className="text-xl">{item.name}</strong>
          <ArrowUpRight className="text-primary" />
        </Row>
        <small>
          {item.days.length} {t('profile.previewDays')}
          {activities.length} {t('profile.previewActivities')}
        </small>
        <div
          className={cn(
            'relative mb-3 grid h-28 auto-cols-fr grid-flow-col items-start pt-2',
            ['text-teal-700', 'text-primary', 'text-amber-700'][index % 3],
          )}
        >
          <svg
            aria-hidden="true"
            viewBox="0 0 100 100"
            preserveAspectRatio="none"
            className="absolute inset-x-0 top-2 h-20 w-full"
          >
            <polyline
              points={stops.map((_, i) => ((i + 0.5) * 100) / stops.length + ',' + (i % 2 ? 70 : 10)).join(' ')}
              stroke="currentColor"
              fill="none"
              strokeDasharray="5 4"
              vectorEffect="non-scaling-stroke"
            />
          </svg>
          {stops.map((s, i) => (
            <span key={i} className={cn('relative grid justify-items-center gap-2 text-center', i % 2 && 'mt-12')}>
              <span className="size-4 rounded-full border-3 border-solid border-current bg-card shadow-ui-sm" />
              <small className="line-clamp-2 text-xs text-foreground">{s}</small>
            </span>
          ))}
        </div>
        <div className="flex items-center gap-2 border-0 border-t border-dashed border-border-subtle pt-3">
          <Faces ids={item.who} />
          <small>
            {item.who.length + 1} {t('profile.previewPeople')}
          </small>
          <span className="ms-auto flex items-center gap-1 text-sm text-primary">
            <ArrowRight size={16} />
            {t('profile.previewItinerary')}
          </span>
        </div>
      </div>
    </button>
  )
}
export function DemoMap({
  visited,
  visits,
  onPlace,
}: {
  visited: number[]
  visits: (number | null)[]
  onPlace: (id: number) => void
}) {
  const t = useUiTranslation()
  return (
    <JourneyAtlas
      destinations={[...visited]
        .sort((a, b) => Number(b >= 34) - Number(a >= 34))
        .map((i) => ({
          id: String(i),
          label: sample.cities[i],
          point: sample.coordinates[i] as [number, number],
          country: i < 34 ? 'VN' : ['JP', 'KR', 'TH', 'SG'][i - 34],
          description: sample.countries[i] + ' · ' + visits[i] + ' ' + t('profile.previewCheckIns'),
          image: <Art pic={sample.pictures[i]} className="size-full object-cover" />,
          open: () => onPlace(i),
        }))}
    />
  )
}
