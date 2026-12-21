import { useRef, useState } from 'react'
import { ChevronLeft, ChevronRight, Globe2, LockKeyhole, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { parseMapCheckIn } from '@/shared/lib/mapCheckIn'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { JournalNote } from '../api/travelResources'

type Entry = JournalNote & { title?: string; place?: string }
type Props = {
  entries: Entry[]
  date: (day: string) => string
  cover: (entry: Entry) => string
  open: (id?: string) => void
}
export default function JourneySlide({ entries, date, cover, open }: Props) {
  const t = useUiTranslation()
  const [id, setId] = useState('')
  const start = useRef<{ x: number; y: number } | null>(null)
  const suppress = useRef(false)
  const index = Math.max(
    0,
    entries.findIndex((entry) => entry.id === id),
  )
  const entry = entries[index]
  if (!entry) return null
  const pin = entry.place && parseMapCheckIn(entry.place)
  const location = pin ? pin.name : entry.place
  const [first, ...rest] = entry.note.split('\n')
  const useFirst = !entry.title && first.length <= 90
  const title = entry.title || (useFirst ? first : t('profile.travelJournal'))
  const excerpt = useFirst ? rest.join(' ').trim() : entry.note
  const move = (step: number) => setId(entries[(index + step + entries.length) % entries.length].id)
  const total = Math.min(5, entries.length)
  const offset = Math.min(Math.max(0, index - 2), entries.length - total)
  return (
    <article
      className="relative isolate h-[262px] min-w-0 overflow-hidden rounded-ui-xl bg-slate-900 text-white @min-[560px]:h-88"
      onKeyDown={(e) => {
        if (e.key === 'ArrowRight' || e.key === 'ArrowLeft') {
          e.preventDefault()
          move(e.key === 'ArrowRight' ? 1 : -1)
        }
      }}
    >
      <button
        type="button"
        className="group absolute inset-0 size-full cursor-pointer touch-pan-y overflow-hidden border-0 bg-transparent p-0 text-start text-white focus-visible:outline-2 focus-visible:-outline-offset-4 focus-visible:outline-white"
        onTouchStart={(e) => {
          suppress.current = false
          const p = e.touches[0]
          start.current = e.touches.length === 1 ? { x: p.clientX, y: p.clientY } : null
        }}
        onTouchEnd={(e) => {
          const p = e.changedTouches[0]
          const s = start.current
          start.current = null
          if (!s) return
          const dx = p.clientX - s.x
          if (Math.abs(dx) > 52 && Math.abs(dx) > 1.5 * Math.abs(p.clientY - s.y)) {
            suppress.current = true
            move(dx < 0 ? 1 : -1)
          }
        }}
        onClick={(e) => {
          if (!suppress.current || e.detail === 0) open(entry.id)
          suppress.current = false
        }}
      >
        <img
          key={entry.id}
          src={entry.photos?.find((photo) => photo.url)?.url || cover(entry)}
          alt=""
          className="absolute inset-0 size-full object-cover motion-safe:transition-transform motion-safe:duration-500 group-hover:scale-105"
        />
        <span className="absolute inset-0 bg-linear-to-t from-slate-950/95 via-slate-950/45 to-transparent" />
        {location && (
          <span className="absolute start-4 top-4 inline-flex max-w-[calc(100%-8rem)] items-center gap-1.5 rounded-full bg-slate-950/55 px-3 py-1.5 text-ui-caption font-semibold backdrop-blur-sm">
            <MapPin size={15} />
            <span className="truncate">{location}</span>
          </span>
        )}
        <span
          className="absolute inset-x-4 bottom-8 grid min-w-0 gap-1.5 @min-[560px]:inset-x-7 @min-[560px]:bottom-10"
          aria-live="polite"
        >
          <span className="flex items-center gap-2 text-ui-caption">
            {entry.shared ? <Globe2 size={15} /> : <LockKeyhole size={15} />}
            <time dateTime={entry.day}>{date(entry.day)}</time>
            <span className="sr-only">{t(entry.shared ? 'common.public' : 'profile.passportPrivate')}</span>
          </span>
          <strong className="line-clamp-2 text-2xl leading-tight font-bold tracking-tight wrap-anywhere @min-[560px]:text-[32px]">
            {title}
          </strong>
          {excerpt && (
            <span className="line-clamp-2 max-w-lg text-ui-label leading-relaxed wrap-anywhere @min-[560px]:text-ui-body">
              {excerpt}
            </span>
          )}
        </span>
      </button>
      {entries.length > 1 && (
        <>
          <div className="absolute end-3 top-3 flex gap-2 @min-[560px]:end-5 @min-[560px]:top-5">
            {[-1, 1].map((step) => (
              <Button
                key={step}
                type="button"
                variant="ghost"
                size="icon"
                className="size-9 rounded-full! bg-white/95 text-slate-800 shadow-ui-sm hover:bg-white hover:text-primary"
                aria-label={t(step < 0 ? 'profile.journeyBack' : 'profile.journeyMore')}
                onClick={() => move(step)}
              >
                {step < 0 ? <ChevronLeft /> : <ChevronRight />}
              </Button>
            ))}
          </div>
          <span
            aria-hidden="true"
            className="pointer-events-none absolute start-4 bottom-4 flex gap-1 @min-[560px]:start-7"
          >
            {entries.slice(offset, offset + total).map((item, j) => (
              <span
                key={item.id}
                className={
                  j + offset === index ? 'h-1 w-5 rounded-full bg-white' : 'size-1 rounded-full bg-white/50'
                }
              />
            ))}
          </span>
        </>
      )}
    </article>
  )
}
