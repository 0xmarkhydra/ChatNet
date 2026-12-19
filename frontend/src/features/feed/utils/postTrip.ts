export type PostTrip = { title: string; destination: string; startDate: string; endDate: string; lookingForCompanion?: boolean }

export const TRIP_LINE_LIMIT = 220
const SEP = ' · '
const COMPANION = '🤝'
const DATES = /^(\d{4}-\d{2}-\d{2})–(\d{4}-\d{2}-\d{2})$/
const clean = (value: string, limit: number) => value.replace(/\s+/g, ' ').replace(/ · /g, ' – ').trim().slice(0, limit)

/** One readable line, e.g. "Hội An 6 ngày · Hội An · 2026-12-12–2026-12-17"; older clients show it as plain text. */
export function serializeTrip(trip: PostTrip): string {
  const title = clean(trip.title, 80)
  if (!title) return ''
  const dates = DATES.test(`${trip.startDate}–${trip.endDate}`) ? `${trip.startDate}–${trip.endDate}` : ''
  return [title, clean(trip.destination, 60), dates, trip.lookingForCompanion ? COMPANION : ''].filter(Boolean).join(SEP)
}

export function parseTrip(line: string): PostTrip | null {
  const parts = line.trim().split(SEP).map(part => part.trim()).filter(Boolean)
  const companion = parts.length > 1 && parts[parts.length - 1] === COMPANION
  if (companion) parts.pop()
  const dates = parts.length > 1 ? DATES.exec(parts[parts.length - 1]) : null
  if (dates) parts.pop()
  if (!parts.length) return null
  return { title: parts[0], destination: parts.slice(1).join(SEP), startDate: dates?.[1] ?? '', endDate: dates?.[2] ?? '', lookingForCompanion: companion }
}

export type TripStatus = 'past' | 'ongoing' | 'upcoming'

const localDay = (date: Date) => [date.getFullYear(), date.getMonth() + 1, date.getDate()].map((part, index) => String(part).padStart(index ? 2 : 4, '0')).join('-')

/** Where the trip sits relative to `now` (viewer's local day); null when the dates are missing or inverted. */
export function tripStatus(trip: Pick<PostTrip, 'startDate' | 'endDate'>, now = new Date()): TripStatus | null {
  if (!tripDays(trip)) return null
  const today = localDay(now)
  return today < trip.startDate ? 'upcoming' : today > trip.endDate ? 'past' : 'ongoing'
}

/** Inclusive day count, or 0 when the dates are missing or inverted. */
export function tripDays(trip: Pick<PostTrip, 'startDate' | 'endDate'>): number {
  const start = Date.parse(trip.startDate + 'T00:00:00Z'), end = Date.parse(trip.endDate + 'T00:00:00Z')
  return Number.isFinite(start) && Number.isFinite(end) && end >= start ? Math.round((end - start) / 86_400_000) + 1 : 0
}
