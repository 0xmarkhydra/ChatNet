import { describe, expect, it, vi } from 'vitest'
import { readCollections, readCollectionItems, readStages, writeTravelResource, ownCollectionPath, readNotes, readSharedStages, publishRecap } from './travelResources'

describe('travel resources', () => {
  const signal = new AbortController().signal
  it('reads collections and encodes the cursor', async () => {
    const collections = [{ id: 'one', title: 'Hanoi', shared: false }]
    const request = vi.fn(async () => Response.json({ collections, nextCursor: 'next' }))
    expect(await readCollections(request, 'a b', signal, 'x+y')).toEqual({ items: collections, nextCursor: 'next' })
    expect(request).toHaveBeenCalledWith('/api/feed/travel/passports/a%20b/collections?after=x%2By', { cache: 'no-store', signal })
  })
  it('rejects malformed items and access errors', async () => {
    await expect(readCollectionItems(async () => Response.json({ items: [{ id: 'x' }], nextCursor: null }), 'user', 'id', signal)).rejects.toThrow()
    await expect(readStages(async () => new Response(null, { status: 403 }), 'trip', signal)).rejects.toThrow()
  })
  it('uses stable resource URLs for retryable writes and deletes', async () => {
    const request = vi.fn(async () => new Response(null, { status: 204 }))
    const path = ownCollectionPath('one')
    const value = { id: 'one', title: 'My trip', shared: false }
    await writeTravelResource(request, path, value, signal)
    await writeTravelResource(request, path, null, signal)
    expect(request).toHaveBeenNthCalledWith(1, path, { cache: 'no-store', method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(value), signal })
    expect(request).toHaveBeenNthCalledWith(2, path, { cache: 'no-store', method: 'DELETE', signal })
  })
})
describe('journal and recap contracts', () => {
  const signal = new AbortController().signal
  it('preserves per-note visibility and rejects inaccessible shared trips', async () => {
    const note = {id:'n',day:'2026-12-15',note:'My note',shared:false}
    const request = vi.fn(async () => Response.json({notes:[note],nextCursor:null}))
    expect((await readNotes(request,'me',signal)).items).toEqual([note])
    await expect(readSharedStages(async () => new Response(null,{status:403}),'owner','trip',signal)).rejects.toThrow()
  })
  it('retries the exact recap request with the same idempotency key', async () => {
    const body = {travelTripId:'trip',content:'Recap',visibility:'private',attachments:[]}
    const request = vi.fn(async () => Response.json({id:42}))
    expect(await publishRecap(request,body,'stable-key',signal)).toBe(42)
    expect(await publishRecap(request,body,'stable-key',signal)).toBe(42)
    expect(request.mock.calls[0]).toEqual(request.mock.calls[1])
    await writeTravelResource(request,'/api/feed/travel/me/trips/trip/stages/stage',{version:2},signal)
    expect(request).toHaveBeenLastCalledWith('/api/feed/travel/me/trips/trip/stages/stage',expect.objectContaining({body:'{"version":2}'}))
  })
})