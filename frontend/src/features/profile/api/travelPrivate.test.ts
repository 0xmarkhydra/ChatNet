import { describe, expect, it, vi } from 'vitest'
import { readTravelNotes, readTravelCheckins, readTravelAnnual, readTravelNote, saveTravelNote, setTravelWish, importTravelLocal } from './travelPrivate'
const signal = new AbortController().signal
const id = '65089e8a-3990-47b4-a044-6683992ec722'
const note = { id, content: 'Hà Nội', createdAt: '2026-01-01T00:00:00Z', updatedAt: '2026-01-01T00:00:00Z' }
const response = (body: unknown) => Response.json(body)
describe('private travel API', () => {
  it('validates notes, cursors, and exact acknowledgements', async () => {
    const request = vi.fn().mockResolvedValueOnce(response({ notes: [note], nextCursor: 'next' }))
      .mockResolvedValueOnce(response({ notes: [], nextCursor: 'next' }))
      .mockResolvedValueOnce(response({ ...note, id: 'wrong' }))
    expect(await readTravelNotes(request, signal)).toEqual({ notes: [note], nextCursor: 'next' })
    await expect(readTravelNotes(request, signal, 'next')).rejects.toThrow()
    await expect(saveTravelNote(request, signal, id, 'Hà Nội', 'new')).rejects.toThrow()
  })
  it('uses a dedicated owner-only read and explicit desired state', async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(null, { status: 404 }))
      .mockResolvedValueOnce(new Response(null, { status: 204 }))
      .mockResolvedValueOnce(new Response(null, { status: 200 }))
    expect(await readTravelNote(request, signal, id)).toBeNull()
    await setTravelWish(request, signal, '01', true)
    expect(request.mock.calls[1][0]).toBe('/api/feed/travel/me/wishes/01')
    expect(request.mock.calls[1][1].method).toBe('PUT')
    await expect(setTravelWish(request, signal, '01', false)).rejects.toThrow()
  })
  it('encodes search filters and validates annual counts', async () => {
    const request = vi.fn().mockResolvedValueOnce(response({ checkins: [{ postId: 10, content: '📍 Hà Nội', createdAt: note.createdAt, mediaCount: 1 }], nextCursor: null }))
      .mockResolvedValueOnce(response({ years: [{ year: 2026, tripsCount: 2, checkinsCount: 3, memoriesCount: 4 }] }))
      .mockResolvedValueOnce(response({ years: [{ year: 2026, tripsCount: -1 }] }))
    const result = await readTravelCheckins(request, signal, 'Hà Nội', 20)
    expect(result.checkins[0].postId).toBe(10)
    expect(request.mock.calls[0][0]).toContain('q=H%C3%A0+N%E1%BB%99i')
    expect(request.mock.calls[0][0]).toContain('before=20')
    expect((await readTravelAnnual(request, signal))[0].memoriesCount).toBe(4)
    await expect(readTravelAnnual(request, signal)).rejects.toThrow()
  })
  it('reuses an import ID and requires a 204 receipt', async () => {
    const request = vi.fn().mockResolvedValueOnce(new Response(null, { status: 204 }))
      .mockResolvedValueOnce(new Response(null, { status: 204 }))
    const batch = { id, notes: [{ id, content: 'Hà Nội' }], codes: ['01'] }
    await importTravelLocal(request, signal, batch)
    await importTravelLocal(request, signal, batch)
    expect(request.mock.calls[0]).toEqual(request.mock.calls[1])
  })
})
