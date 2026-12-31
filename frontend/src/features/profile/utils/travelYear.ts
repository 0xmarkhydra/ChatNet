import { parsePostExtras, type Post } from '../../feed'
import type { TravelTrip } from '../api/travelPassport'
import type { TravelMedia } from '../components/TravelMediaViewer'
import type { checkInEntries } from './travelEntries'

export type YearLeg = {
  id: string; title: string; place: string; start: string; end: string
  trip: boolean; quote: string; photos: TravelMedia[]; post?: Post
}

const day = (value: string) => value.slice(0, 10)

export function tripDays(start: string, end: string) {
  const span = Math.round((Date.parse(day(end)) - Date.parse(day(start))) / 86_400_000) + 1
  return Number.isFinite(span) && span > 0 ? span : 0
}

/** One leg per trip, plus one per place checked in outside any trip. Only real data, so a quiet year stays short. */
export function yearLegs(
  year: string,
  trips: TravelTrip[],
  entries: ReturnType<typeof checkInEntries>,
  photosFor: (destination: string, start: string, end: string) => TravelMedia[],
): YearLeg[] {
  const inYear = entries.filter(e => e.date.startsWith(year) && Number.isFinite(Date.parse(e.date)))
    .sort((a, b) => a.date.localeCompare(b.date))
  const images = (list: typeof inYear): TravelMedia[] => list.flatMap(e => e.media
    .filter(a => a.kind === 'image')
    .map(a => ({ ...a, url: a.url!, location: e.label, date: e.date })))
  const caption = (list: typeof inYear) => {
    for (const e of list) {
      const value = parsePostExtras(e.post.content ?? '').caption.replace(/\[map:[^\]]*\]/g, '').trim()
      if (value) return value
    }
    return ''
  }
  const used = new Set<(typeof inYear)[number]>()
  const legs: YearLeg[] = trips
    .filter(t => t.startDate.startsWith(year) && Number.isFinite(Date.parse(t.startDate)))
    .map(trip => {
      const own = inYear.filter(e => day(e.date) >= day(trip.startDate) && day(e.date) <= day(trip.endDate))
      own.forEach(e => used.add(e))
      const found = photosFor(trip.destination, trip.startDate, trip.endDate)
      return {
        id: 'trip:' + trip.id, title: trip.title, place: trip.destination,
        start: trip.startDate, end: trip.endDate, trip: true,
        quote: caption(own), photos: found.length ? found : images(own),
      }
    })
  const places = new Map<string, typeof inYear>()
  for (const e of inYear) {
    if (used.has(e)) continue
    const list = places.get(e.label)
    if (list) list.push(e)
    else places.set(e.label, [e])
  }
  for (const [label, list] of places) legs.push({
    id: 'place:' + label, title: label.split(',')[0], place: label,
    start: list[0].date, end: list[list.length - 1].date, trip: false,
    quote: caption(list), photos: images(list), post: list[0].post,
  })
  return legs.sort((a, b) => a.start.localeCompare(b.start))
}
