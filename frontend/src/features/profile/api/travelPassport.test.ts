import { describe, expect, it, vi } from 'vitest'
import { parseTravelPassport, readTravelPassport, readTravelTrips, saveTravelTrip, deleteTravelTrip, saveTravelVisibility, TravelRequestError } from './travelPassport'

const visit = { code: 'VN', firstVisitedAt: '2026-12-10T00:00:00Z' }
const trip = { id: 'test-trip', title: 'Test trip', destination: 'Hà Nội', startDate: '2026-12-10', endDate: '2026-12-12', shared: true, current: true, lookingForCompanion: false }
const summary = {
  isOwner: false, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'VN-2025-07-01',
  provincesVisited: 0, provincesTotal: 34, countriesCount: 1, tripsCount: 1, tripsThisMonth: 1,
  provinces: [], countries: [visit], trips: [trip, { ...trip, id: 'private', shared: false }], currentTrip: trip, badges: ['first_checkin'],
}

describe('travel passport API contract', () => {
  it('preserves a confirmed zero and filters private trip objects for visitors', () => {
    const result = parseTravelPassport(summary, false)
    expect(result.provincesVisited).toBe(0)
    expect(result.provinces).toEqual([])
    expect(result.trips).toEqual([trip])
    expect(result.countries).toEqual([visit])
  })
  it('fails closed for counts-only and private passports, even with extra detail fields', () => {
    const counts = parseTravelPassport({ ...summary, visibility: 'counts' }, false)
    expect(counts.countriesCount).toBe(1)
    for (const field of ['provincesTotal', 'provinces', 'countries', 'trips', 'currentTrip', 'badges'] as const) expect(counts[field]).toBeNull()
    const hidden = parseTravelPassport({ ...summary, visibility: 'private' }, false)
    for (const field of ['provincesVisited', 'countriesCount', 'tripsCount', 'tripsThisMonth', 'countries', 'badges'] as const) expect(hidden[field]).toBeNull()
  })
  it('retains owner details without treating private as a visitor scope', () => {
    const result = parseTravelPassport({ ...summary, isOwner: true, visibility: 'private' }, true)
    expect(result.provincesTotal).toBe(34)
    expect(result.countries).toEqual([visit])
    expect(result.trips).toHaveLength(2)
  })
  it('does not turn an unresolved count into zero', () => {
    const result = parseTravelPassport({ ...summary, geographyStatus: 'unavailable' }, false)
    expect(result.provincesVisited).toBeNull()
    expect(result.countriesCount).toBeNull()
    expect(result.tripsCount).toBe(1)
  })
  it('rejects malformed payloads and mismatched ownership', () => {
    expect(() => parseTravelPassport([], false)).toThrow()
    expect(() => parseTravelPassport(summary, true)).toThrow()
    expect(() => parseTravelPassport({ ...summary, visibility: ['details'] }, false)).toThrow()
    expect(() => parseTravelPassport({ ...summary, geographyStatus: ['ready'] }, false)).toThrow()
  })
  it('uses the authenticated request transport with encoded username, abort and no-store', async () => {
    const signal = new AbortController().signal
    const request = vi.fn(async () => new Response(JSON.stringify(summary)))
    await readTravelPassport(request, 'a/b', false, signal)
    expect(request).toHaveBeenCalledWith('/api/feed/travel/passports/a%2Fb', { cache: 'no-store', signal })
  })
  it('does not accept non-success responses', async () => {
    await expect(readTravelPassport(async () => new Response('not found', { status: 404 }), 'visitor', false, new AbortController().signal)).rejects.toThrow()
  })
})

describe('travel passport writes', () => {
  const signal = new AbortController().signal
  it('sends stable trip IDs with PUT, and rejects a mismatched canonical response', async () => {
    const request = vi.fn(async () => new Response(JSON.stringify(trip)))
    expect(await saveTravelTrip(request, trip, signal)).toEqual(trip)
    expect(request).toHaveBeenCalledWith('/api/feed/travel/me/trips/test-trip', expect.objectContaining({ method: 'PUT', body: JSON.stringify(trip), signal }))
    await expect(saveTravelTrip(async () => new Response(JSON.stringify({ ...trip, id: 'other' })), trip, signal)).rejects.toThrow()
    await expect(saveTravelTrip(async () => Response.json({ ...trip, shared: false }), trip, signal)).rejects.toThrow()
  })
  it('preserves the 409 conflict status instead of assuming a JSON error', async () => {
    await expect(saveTravelTrip(async () => new Response('conflict', { status: 409 }), trip, signal)).rejects.toMatchObject({ status: 409 })
    await expect(saveTravelTrip(async () => new Response('conflict', { status: 409 }), trip, signal)).rejects.toBeInstanceOf(TravelRequestError)
  })
  it('loads the private owner trip collection with an encoded cursor', async () => {
    const request = vi.fn(async () => new Response(JSON.stringify({ trips: [{ ...trip, shared: false }], nextCursor: null })))
    expect((await readTravelTrips(request, 'owner', signal, 'cursor+1')).trips[0].shared).toBe(false)
    expect(request).toHaveBeenCalledWith('/api/feed/travel/passports/owner/trips?limit=20&after=cursor%2B1', { signal, cache: 'no-store' })
  })
  it('requires canonical visibility acknowledgement and handles idempotent deletion', async () => {
    const request = vi.fn(async () => new Response(JSON.stringify({ visibility: 'private' })))
    expect(await saveTravelVisibility(request, 'private', signal)).toBe('private')
    expect(request).toHaveBeenCalledWith('/api/feed/travel/me/settings', expect.objectContaining({ method: 'PUT', body: JSON.stringify({ visibility: 'private' }) }))
    await expect(saveTravelVisibility(request, 'counts', signal)).rejects.toThrow()
    const remove = vi.fn(async () => new Response(null, { status: 204 }))
    await deleteTravelTrip(remove, trip.id, signal)
    await deleteTravelTrip(remove, trip.id, signal)
    expect(remove).toHaveBeenCalledTimes(2)
    await expect(deleteTravelTrip(async () => new Response('ok'), trip.id, signal)).rejects.toThrow('Invalid delete acknowledgement')
  })
})