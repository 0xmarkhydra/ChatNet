import { describe, expect, it } from 'vitest'
import { parseTravelSnapshot } from './travelSnapshot'

const raw = (over: Record<string, unknown>) => ({
  isOwner: false, visibility: 'details',
  currentTrip: { id: 'a', title: 'Phố cổ', destination: 'Hội An', startDate: '2026-12-26', endDate: '2026-12-30', shared: true, current: true },
  trips: [
    { id: 'a', title: 'Phố cổ', destination: 'Hội An', startDate: '2026-12-26', endDate: '2026-12-30', shared: true, current: true },
    { id: 'b', title: 'Riêng tư', destination: 'Huế', startDate: '2027-01-02', endDate: '2027-01-04', shared: false, current: false },
  ],
  ...over,
})

describe('parseTravelSnapshot', () => {
  it("keeps another person's shared trips only", () => {
    const view = parseTravelSnapshot(raw({}))
    expect(view?.currentTrip?.destination).toBe('Hội An')
    expect(view?.trips?.map(trip => trip.id)).toEqual(['a'])
  })

  it('shows nothing when their passport hides details', () => {
    expect(parseTravelSnapshot(raw({ visibility: 'counts' }))).toBeNull()
    expect(parseTravelSnapshot('nope')).toBeNull()
  })

  it('lets the owner see their own unshared trips', () => {
    expect(parseTravelSnapshot(raw({ isOwner: true, visibility: 'private' }))?.trips).toHaveLength(2)
  })
})
