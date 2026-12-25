import { describe, expect, it } from 'vitest'
import { tripDays, yearLegs } from './travelYear'
import type { checkInEntries } from './travelEntries'

const trip = { id: 't1', title: 'Hội An', destination: 'Hội An', startDate: '2026-06-12', endDate: '2026-06-14', shared: true, current: false, lookingForCompanion: false }
const entry = (label: string, date: string, caption = '') => ({
  label, date, pin: null, media: [], post: { id: 1, content: '📍 ' + label + '\n' + caption },
}) as unknown as ReturnType<typeof checkInEntries>[number]

describe('year legs', () => {
  it('folds check-ins into their trip and groups the rest by place, in date order', () => {
    const legs = yearLegs('2026', [trip], [
      entry('Hội An', '2026-06-13T01:00:00Z', 'Đèn lồng'),
      entry('Huế', '2026-02-01T01:00:00Z'),
      entry('Huế', '2026-02-02T01:00:00Z'),
      entry('Huế', '2025-02-02T01:00:00Z'),
    ], () => [])
    expect(legs.map(l => l.id)).toEqual(['place:Huế', 'trip:t1'])
    expect(legs[1].quote).toBe('Đèn lồng')
    expect(legs[0].end).toBe('2026-02-02T01:00:00Z')
  })
  it('stays empty without data and counts inclusive days', () => {
    expect(yearLegs('2026', [], [], () => [])).toEqual([])
    expect(tripDays('2026-06-12', '2026-06-14')).toBe(3)
    expect(tripDays('2026-06-14', '2026-06-12')).toBe(0)
  })
})
