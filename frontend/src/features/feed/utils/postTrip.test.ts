import { expect, it } from 'vitest'
import { composePostContent, parsePostExtras } from './postExtras'
import { parseTrip, serializeTrip, tripDays, tripStatus } from './postTrip'

const trip = { title: 'Hội An và Đà Nẵng · 6 ngày', destination: 'Hội An', startDate: '2026-12-12', endDate: '2026-12-17' }

it('serializes to one readable line and parses it back', () => {
  const line = serializeTrip(trip)
  expect(line).toBe('Hội An và Đà Nẵng – 6 ngày · Hội An · 2026-12-12–2026-12-17')
  expect(parseTrip(line)).toEqual({ title: 'Hội An và Đà Nẵng – 6 ngày', destination: 'Hội An', startDate: '2026-12-12', endDate: '2026-12-17', lookingForCompanion: false })
})

it('copes with missing destination or dates', () => {
  expect(parseTrip(serializeTrip({ ...trip, destination: '' }))).toMatchObject({ destination: '', startDate: '2026-12-12' })
  expect(parseTrip(serializeTrip({ ...trip, startDate: '', endDate: '' }))).toMatchObject({ destination: 'Hội An', startDate: '' })
  expect(serializeTrip({ ...trip, title: '  ' })).toBe('')
  expect(parseTrip('')).toBeNull()
})

it('counts inclusive days', () => {
  expect(tripDays(trip)).toBe(6)
  expect(tripDays({ startDate: '2026-12-17', endDate: '2026-12-12' })).toBe(0)
  expect(tripDays({ startDate: '', endDate: '' })).toBe(0)
})

it('round-trips through post content between feeling and rating lines', () => {
  const content = composePostContent({ caption: 'Xem nhé', location: '', taggedUsernames: [], feelingId: '', trip: serializeTrip(trip), rating: '5', tip: 'Sớm' })
  expect(content.split('\n')[0]).toBe('🧳 ' + serializeTrip(trip))
  expect(parsePostExtras(content)).toMatchObject({ trip: serializeTrip(trip), rating: '5', tip: 'Sớm', caption: 'Xem nhé' })
})

it('labels a trip by where today falls', () => {
  expect(tripStatus(trip, new Date(2026, 11, 11))).toBe('upcoming')
  expect(tripStatus(trip, new Date(2026, 11, 12))).toBe('ongoing')
  expect(tripStatus(trip, new Date(2026, 11, 17, 23, 59))).toBe('ongoing')
  expect(tripStatus(trip, new Date(2026, 11, 18))).toBe('past')
  expect(tripStatus({ startDate: '', endDate: '' }, new Date(2026, 11, 12))).toBeNull()
})

it('keeps the looking-for-companion flag through the line', () => {
  const line = serializeTrip({ ...trip, lookingForCompanion: true })
  expect(line.endsWith(' · 🤝')).toBe(true)
  expect(parseTrip(line)).toMatchObject({ title: trip.title.replace(' · ', ' – '), destination: 'Hội An', startDate: '2026-12-12', endDate: '2026-12-17', lookingForCompanion: true })
  expect(parseTrip(serializeTrip(trip))?.lookingForCompanion).toBe(false)
  expect(parseTrip(serializeTrip({ ...trip, startDate: '', endDate: '', destination: '', lookingForCompanion: true }))).toMatchObject({ destination: '', lookingForCompanion: true })
})
