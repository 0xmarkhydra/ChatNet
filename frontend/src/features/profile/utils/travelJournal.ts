import type { TravelCatalog, TravelPassport, TravelTrip } from '../api/travelPassport'
import type { CheckInEntry } from './travelEntries'

export type JournalFilter = 'all' | 'checkins' | 'places' | 'trips'
type JournalKind = 'profile.travelLoadedCheckins' | 'profile.visitedProvinces' | 'profile.visitedCountries'
  | 'profile.travelTripStart' | 'profile.travelTripEnd'

type JournalEvent = {
  id: string
  title: string
  date: string
  kind: JournalKind
  timestamp: number
  month: string
  year: string
}
type JournalSource = {
  checkins: readonly CheckInEntry[]
  data: TravelPassport | null
  catalog: TravelCatalog | null
  trips?: readonly TravelTrip[]
  locale: string
  today: string
}

/** Build a UTC timeline from the accepted snapshot, parsing each event date once. */
export function projectTravelJournal({ checkins, data, catalog, trips, locale, today }: JournalSource) {
  const names = new Map(catalog?.provinces.map(p => [p.code, p.name]))
  const regions = new Intl.DisplayNames([locale], { type: 'region', fallback: 'code' })
  const byId = new Map(checkins.map(({ post }) => ['checkin:' + post.id, post]))
  const events: JournalEvent[] = []
  const add = (id: string, title: string, date: string, kind: JournalKind) => {
    const timestamp = Date.parse(date)
    if (!Number.isFinite(timestamp)) return
    const calendar = new Date(timestamp)
    events.push({ id, title, date, kind, timestamp, month: calendar.toISOString().slice(0, 7), year: calendar.getUTCFullYear().toString() })
  }
  for (const { post, label } of checkins) add('checkin:' + post.id, label, post.createdAt, 'profile.travelLoadedCheckins')
  for (const visit of data?.provinces ?? []) add('p' + visit.code, names.get(visit.code) ?? visit.code, visit.firstVisitedAt, 'profile.visitedProvinces')
  for (const visit of data?.countries ?? []) {
    const name = /^[A-Z]{2}$/.test(visit.code) ? regions.of(visit.code) ?? visit.code : visit.code
    add('c' + visit.code, name, visit.firstVisitedAt, 'profile.visitedCountries')
  }
  for (const trip of trips ?? data?.trips ?? []) {
    if (trip.startDate > today) continue
    add('s' + trip.id, trip.title, trip.startDate, 'profile.travelTripStart')
    if (trip.endDate <= today) add('e' + trip.id, trip.title, trip.endDate, 'profile.travelTripEnd')
  }
  events.sort((a, b) => b.timestamp - a.timestamp)
  return { events, byId, years: [...new Set(events.map(event => event.year))] }
}

const category: Record<JournalKind, Exclude<JournalFilter, 'all'>> = {
  'profile.travelLoadedCheckins': 'checkins',
  'profile.visitedProvinces': 'places',
  'profile.visitedCountries': 'places',
  'profile.travelTripStart': 'trips',
  'profile.travelTripEnd': 'trips',
}

export function groupTravelJournal(projection: ReturnType<typeof projectTravelJournal>, year: string, filter: JournalFilter) {
  const effectiveYear = projection.years.includes(year) ? year : ''
  const groups = new Map<string, JournalEvent[]>()
  for (const event of projection.events) {
    if (effectiveYear && !event.month.startsWith(effectiveYear)) continue
    if (filter !== 'all' && category[event.kind] !== filter) continue
    const list = groups.get(event.month) ?? []
    list.push(event)
    groups.set(event.month, list)
  }
  return { effectiveYear, groups }
}
