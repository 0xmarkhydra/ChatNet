// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { useTravelTripPages } from './useTravelTripPages'
import type { TravelTrip } from '../api/travelPassport'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const trip = (id: string): TravelTrip => ({ id, title: id, destination: 'Hanoi', startDate: '2026-01-01', endDate: '2026-01-02', shared: true, current: false, lookingForCompanion: false })

it('loads paginated trips, deduplicates IDs and resets on account change', async () => {
  const request = vi.fn(async (path: string) => Response.json(path.includes('after=next')
    ? { trips: [trip('b'), trip('c')], nextCursor: null }
    : { trips: [trip('a'), trip('b')], nextCursor: 'next' }))
  const root = createRoot(document.createElement('div'))
  let value: ReturnType<typeof useTravelTripPages>
  function View({ account, enabled = true }: { account: string; enabled?: boolean }) {
    value = useTravelTripPages(request, account, account, enabled)
    return null
  }
  try {
    await act(async () => root.render(<View account="alice" enabled={false} />))
    expect(request).not.toHaveBeenCalled()
    await act(async () => root.render(<View account="alice" />))
    expect(value!.trips.map(t => t.id)).toEqual(['a', 'b'])
    expect(value!.cursor).toBe('next')
    await act(async () => { await value!.more() })
    expect(value!.trips.map(t => t.id)).toEqual(['a', 'b', 'c'])
    expect(value!.cursor).toBeNull()
    await act(async () => root.render(<View account="bob" />))
    expect(value!.trips.map(t => t.id)).toEqual(['a', 'b'])
    expect(request.mock.calls.at(-1)?.[0]).toContain('/bob/trips?')
  } finally { await act(async () => root.unmount()) }
})
