import { describe, expect, it, vi } from 'vitest'
import { executeTravelMutation, verifyTravelMutation } from './travelMutation'
import type { TravelTrip } from './travelPassport'

const trip: TravelTrip = { id: 'f80cf213-80a8-4fc0-979e-b791ccb96ef4', title: 'Trip', destination: 'Hanoi', startDate: '2026-01-01', endDate: '2026-01-02', shared: false, current: false, lookingForCompanion: false }
const passport = (isOwner = true) => Response.json({ isOwner, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'test' })
const page = (trips: TravelTrip[], nextCursor: string | null = null) => Response.json({ trips, nextCursor })
const signal = () => new AbortController().signal
const save = { kind: 'save', trip } as const
const remove = { kind: 'delete', id: trip.id } as const

describe('travel mutation reconciliation', () => {
  it('accepts an acknowledged write without another request', async () => {
    const request = vi.fn(async () => Response.json(trip))
    expect(await executeTravelMutation(request, 'alice', save, signal())).toEqual(save)
    expect(request).toHaveBeenCalledOnce()
  })
  it('reconciles a lost ACK by owner-only reads, never a second write', async () => {
    const request = vi.fn().mockRejectedValueOnce(new TypeError('lost ACK')).mockResolvedValueOnce(passport()).mockResolvedValueOnce(page([trip]))
    expect(await executeTravelMutation(request, 'alice', save, signal())).toEqual(save)
    expect(request.mock.calls.map(([, init]) => init?.method ?? 'GET')).toEqual(['PUT', 'GET', 'GET'])
  })
  it('preserves a definitive conflict and does not replay', async () => {
    const request = vi.fn(async () => new Response(null, { status: 409 }))
    await expect(executeTravelMutation(request, 'alice', save, signal())).rejects.toMatchObject({ status: 409 })
    expect(request).toHaveBeenCalledOnce()
  })
  it('does not confirm mismatched data or another account', async () => {
    const request = vi.fn().mockResolvedValueOnce(passport()).mockResolvedValueOnce(page([{ ...trip, shared: true }]))
    expect(await verifyTravelMutation(request, 'alice', save, signal())).toBeNull()
    const visitor = vi.fn(async () => passport(false))
    await expect(verifyTravelMutation(visitor, 'alice', remove, signal())).rejects.toThrow()
    expect(visitor).toHaveBeenCalledOnce()
  })
  it('observes deletion only in a complete single page; never infers it from a partial scan', async () => {
    const complete = vi.fn().mockResolvedValueOnce(passport()).mockResolvedValueOnce(page([]))
    expect(await verifyTravelMutation(complete, 'alice', remove, signal())).toEqual(remove)
    const first = Array.from({ length: 20 }, (_, i) => ({ ...trip, id: '00000000-0000-4000-8000-' + String(i + 1).padStart(12, '0') }))
    const multiple = vi.fn().mockResolvedValueOnce(passport()).mockResolvedValueOnce(page(first, first[19].id)).mockResolvedValueOnce(page([]))
    expect(await verifyTravelMutation(multiple, 'alice', remove, signal())).toBeNull()
    const malformed = vi.fn().mockResolvedValueOnce(passport()).mockResolvedValueOnce(page([], ''))
    await expect(verifyTravelMutation(malformed, 'alice', remove, signal())).rejects.toThrow('Invalid travel pagination')
  })
  it('stops on an aborted session, without a follow-up read', async () => {
    const controller = new AbortController()
    const request = vi.fn(async () => { controller.abort(); throw new TypeError('lost ACK') })
    await expect(executeTravelMutation(request, 'alice', save, controller.signal)).rejects.toMatchObject({ name: 'AbortError' })
    expect(request).toHaveBeenCalledOnce()
  })
})
