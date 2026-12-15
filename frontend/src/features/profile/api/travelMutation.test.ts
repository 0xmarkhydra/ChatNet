import { describe, expect, it, vi } from 'vitest'
import { executeTravelMutation } from './travelMutation'
import type { TravelTrip } from './travelPassport'

const trip: TravelTrip = { id: 'trip-1', title: 'Hà Nội', destination: 'Việt Nam', startDate: '2026-12-10', endDate: '2026-12-12', shared: true, current: false, lookingForCompanion: false }
const signal = () => new AbortController().signal
const page = (trips: TravelTrip[], nextCursor: string | null = null) => Response.json({ trips, nextCursor })

describe('travel mutation reconciliation', () => {
  it('accepts canonical ACK without another read or write', async () => {
    const request = vi.fn(async () => Response.json(trip))
    expect(await executeTravelMutation(request, 'alice', { kind: 'save', trip }, signal())).toEqual({ kind: 'save', trip })
    expect(request).toHaveBeenCalledTimes(1)
  })
  it('verifies an uncertain save by stable UUID and complete desired state, without replay', async () => {
    const firstPage = Array.from({ length: 20 }, (_, i) => ({ ...trip, id: 'first-' + String(i).padStart(2, '0') }))
    const request = vi.fn().mockRejectedValueOnce(new Error('connection lost')).mockResolvedValueOnce(page(firstPage, firstPage[19].id)).mockResolvedValueOnce(page([trip]))
    expect(await executeTravelMutation(request, 'alice', { kind: 'save', trip }, signal())).toEqual({ kind: 'save', trip })
    expect(request).toHaveBeenCalledTimes(3)
    expect(request.mock.calls.slice(1).every(([, init]) => !init.method)).toBe(true)
  })
  it('does not treat the same ID with different data as success', async () => {
    const request = vi.fn().mockRejectedValueOnce(new Error('connection lost')).mockResolvedValueOnce(page([{ ...trip, title: 'Other' }]))
    await expect(executeTravelMutation(request, 'alice', { kind: 'save', trip }, signal())).rejects.toThrow('connection lost')
    expect(request).toHaveBeenCalledTimes(2)
  })
  it('preserves a confirmed 409 without retrying or reconciling it', async () => {
    const request = vi.fn(async () => new Response('conflict', { status: 409 }))
    await expect(executeTravelMutation(request, 'alice', { kind: 'save', trip }, signal())).rejects.toMatchObject({ status: 409 })
    expect(request).toHaveBeenCalledTimes(1)
  })
  it('confirms deletion only after a complete authoritative lookup', async () => {
    const intent = { kind: 'delete', id: trip.id } as const
    const ok = vi.fn().mockResolvedValueOnce(new Response(null, { status: 503 })).mockResolvedValueOnce(page([]))
    expect(await executeTravelMutation(ok, 'alice', intent, signal())).toEqual(intent)
    const stalled = vi.fn().mockRejectedValueOnce(new Error('lost ACK')).mockResolvedValueOnce(page([], 'cursor')).mockResolvedValueOnce(page([], 'cursor'))
    await expect(executeTravelMutation(stalled, 'alice', intent, signal())).rejects.toThrow('lost ACK')
    const incomplete = vi.fn().mockRejectedValueOnce(new Error('lost ACK')).mockResolvedValueOnce(page([], ''))
    await expect(executeTravelMutation(incomplete, 'alice', intent, signal())).rejects.toThrow('lost ACK')
    const present = vi.fn().mockRejectedValueOnce(new Error('lost ACK')).mockResolvedValueOnce(page([trip]))
    await expect(executeTravelMutation(present, 'alice', intent, signal())).rejects.toThrow('lost ACK')
  })
  it('confirms privacy only through the owner passport', async () => {
    const intent = { kind: 'visibility', visibility: 'private' } as const
    const request = vi.fn().mockRejectedValueOnce(new Error('lost ACK')).mockResolvedValueOnce(Response.json({ isOwner: true, visibility: 'private', geographyStatus: 'ready', catalogVersion: 'test' }))
    expect(await executeTravelMutation(request, 'alice', intent, signal())).toEqual(intent)
    expect(request.mock.calls[1][0]).toBe('/api/feed/travel/passports/alice')
  })
  it('stops reconciliation when the session request is aborted', async () => {
    const controller = new AbortController()
    const request = vi.fn(async () => { controller.abort(); throw new Error('aborted') })
    await expect(executeTravelMutation(request, 'alice', { kind: 'save', trip }, controller.signal)).rejects.toMatchObject({ name: 'AbortError' })
    expect(request).toHaveBeenCalledTimes(1)
  })
})
