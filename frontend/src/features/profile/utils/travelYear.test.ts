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

  it('selects the first nonempty caption after sorting and preserves image ordering', () => {
    const earlier = entry('Hue', '2026-02-01T00:00:00Z', '[map:21,105]')
    const first = entry('Hue', '2026-02-02T00:00:00Z', 'First caption [map:21,105]')
    const later = entry('Hue', '2026-02-03T00:00:00Z', 'Later caption')
    const image = { kind: 'image' as const, storageRef: 'fixture', name: 'image.jpg', sizeBytes: 1, contentType: 'image/jpeg', url: '/fixture.jpg' }
    earlier.media.push(image)
    later.media.push({ ...image, kind: 'video' }, { ...image, url: '/second.jpg' })
    const entries = [later, earlier, first]
    for (const item of entries) {
      Object.freeze(item.media)
      Object.freeze(item.post)
      Object.freeze(item)
    }
    Object.freeze(entries)
    const [leg] = yearLegs('2026', [], entries, () => [])
    expect(leg.quote).toBe('First caption')
    expect(leg.post).toBe(earlier.post)
    expect(leg.photos.map(photo => [photo.url, photo.date])).toEqual([
      ['/fixture.jpg', earlier.date], ['/second.jpg', later.date],
    ])
    expect(entries).toEqual([later, earlier, first])
  })

  it('keeps an overlapping check-in in both trip summaries and not in a separate place', () => {
    const second = { ...trip, id: 't2', startDate: '2026-06-13', endDate: '2026-06-15' }
    const shared = entry('Hoi An', '2026-06-13T12:00:00Z', 'Shared memory')
    const nearby = entry('Hoi An', '2026-06-16T12:00:00Z', 'After trip')
    const cover = { kind: 'image' as const, storageRef: 'fixture', name: 'cover.jpg', sizeBytes: 1, contentType: 'image/jpeg', url: '/cover.jpg' }
    const legs = yearLegs('2026', [trip, second], [nearby, shared], () => [cover])
    expect(legs.map(leg => [leg.id, leg.quote])).toEqual([
      ['trip:t1', 'Shared memory'], ['trip:t2', 'Shared memory'], ['place:Hoi An', 'After trip'],
    ])
    expect(legs.slice(0, 2).map(leg => leg.photos)).toEqual([[cover], [cover]])
  })

  it('keeps one ordered summary for thousands of check-ins at the same place', () => {
    const rows = Array.from({ length: 1000 }, (_, index) => entry(
      'Hue', new Date(Date.UTC(2026, 0, 1, 0, index)).toISOString(),
      index === 0 ? 'First memory' : 'Later memory',
    ))
    const shuffled = [...rows].reverse()
    Object.freeze(shuffled)
    const legs = yearLegs('2026', [], shuffled, () => [])
    expect(legs).toHaveLength(1)
    expect(legs[0]).toMatchObject({
      id: 'place:Hue', quote: 'First memory', start: rows[0].date,
      end: rows[rows.length - 1].date,
    })
    expect(legs[0].post).toBe(rows[0].post)
    expect(shuffled[0]).toBe(rows[rows.length - 1])
  })
})
