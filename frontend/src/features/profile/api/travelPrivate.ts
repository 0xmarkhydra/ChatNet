import type { ProfileRequest } from './profile'
import { TravelRequestError } from './travelPassport'

export type TravelNote = { id: string; content: string; createdAt: string; updatedAt: string }
export type TravelCheckin = { postId: number; content: string; createdAt: string; mediaCount: number }
export type TravelYear = { year: number; tripsCount: number; checkinsCount: number; memoriesCount: number }
const base = '/api/feed/travel/me/'
const record = (v: unknown): v is Record<string, unknown> => !!v && typeof v === 'object' && !Array.isArray(v)
const count = (v: unknown): v is number => typeof v === 'number' && Number.isSafeInteger(v) && v >= 0
const timestamp = (v: unknown): v is string => typeof v === 'string' && Number.isFinite(Date.parse(v))
export const isNoteId = (v: unknown): v is string => typeof v === 'string' && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v)
export const isWishCode = (v: unknown): v is string => typeof v === 'string' && /^(?:[A-Z]{2}|\d{2})$/.test(v)
export const validNoteText = (v: unknown): v is string => typeof v === 'string' && !!v.trim() && Array.from(v.trim()).length <= 2000 && !Array.from(v).some(ch => { const code = ch.codePointAt(0)!; return (code < 32 && code !== 9 && code !== 10 && code !== 13) || (code >= 127 && code <= 159) })
const note = (v: unknown): v is TravelNote => record(v) && isNoteId(v.id) && validNoteText(v.content) && timestamp(v.createdAt) && timestamp(v.updatedAt)
const checkin = (v: unknown): v is TravelCheckin => record(v) && count(v.postId) && v.postId > 0 && typeof v.content === 'string' && timestamp(v.createdAt) && count(v.mediaCount)
const annual = (v: unknown): v is TravelYear => record(v) && count(v.year) && count(v.tripsCount) && count(v.checkinsCount) && count(v.memoriesCount)
const array = <T,>(v: unknown, valid: (x: unknown) => x is T): T[] => {
  if (!Array.isArray(v) || !v.every(valid)) throw new Error('Invalid travel response')
  return v
}
async function get(request: ProfileRequest, path: string, signal: AbortSignal) {
  const res = await request(base + path, { cache: 'no-store', signal })
  if (!res.ok) throw new TravelRequestError(res.status)
  const value: unknown = await res.json()
  if (!record(value)) throw new Error('Invalid travel response')
  return value
}
export async function readTravelNotes(request: ProfileRequest, signal: AbortSignal, after?: string) {
  const params = new URLSearchParams({ limit: '20' })
  if (after) params.set('after', after)
  const raw = await get(request, 'notes?' + params, signal)
  if (raw.nextCursor !== null && (typeof raw.nextCursor !== 'string' || !raw.nextCursor || raw.nextCursor === after)) throw new Error('Invalid note cursor')
  return { notes: array(raw.notes, note), nextCursor: raw.nextCursor }
}
export async function readTravelNote(request: ProfileRequest, signal: AbortSignal, id: string) {
  const response = await request(base + 'notes/' + encodeURIComponent(id), { signal, cache: 'no-store' })
  if (response.status === 404) return null
  if (!response.ok) throw new TravelRequestError(response.status)
  const raw: unknown = await response.json()
  if (!note(raw) || raw.id !== id) throw new Error('Invalid travel note')
  return raw
}
export async function readTravelWishes(request: ProfileRequest, signal: AbortSignal) {
  return array((await get(request, 'wishes', signal)).codes, isWishCode)
}
export async function readTravelCheckins(request: ProfileRequest, signal: AbortSignal, q: string, before?: number) {
  const params = new URLSearchParams({ limit: '20', q })
  if (before !== undefined) params.set('before', String(before))
  const raw = await get(request, 'checkins?' + params, signal)
  if (raw.nextCursor !== null && (!count(raw.nextCursor) || raw.nextCursor === 0 || (before !== undefined && raw.nextCursor >= before))) throw new Error('Invalid check-in cursor')
  return { checkins: array(raw.checkins, checkin), nextCursor: raw.nextCursor }
}
export async function readTravelAnnual(request: ProfileRequest, signal: AbortSignal) {
  return array((await get(request, 'annual', signal)).years, annual)
}
export async function saveTravelNote(request: ProfileRequest, signal: AbortSignal, id: string, content: string, version: string) {
  const res = await request(base + 'notes/' + encodeURIComponent(id) + '?' + new URLSearchParams({ version }), { method: 'PUT', signal, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ content }) })
  if (!res.ok) throw new TravelRequestError(res.status)
  const raw: unknown = await res.json()
  if (!note(raw) || raw.id !== id || raw.content !== content.trim()) throw new Error('Invalid note acknowledgement')
  return raw
}
async function writeEmpty(request: ProfileRequest, signal: AbortSignal, path: string, method: 'PUT' | 'DELETE') {
  const res = await request(base + path, { method, signal })
  if (!res.ok) throw new TravelRequestError(res.status)
  if (res.status !== 204) throw new Error('Invalid travel acknowledgement')
}
export const deleteTravelNote = (request: ProfileRequest, signal: AbortSignal, id: string, version: string) =>
  writeEmpty(request, signal, 'notes/' + encodeURIComponent(id) + '?' + new URLSearchParams({ version }), 'DELETE')
export const setTravelWish = (request: ProfileRequest, signal: AbortSignal, code: string, saved: boolean) =>
  writeEmpty(request, signal, 'wishes/' + encodeURIComponent(code), saved ? 'PUT' : 'DELETE')

export async function importTravelLocal(request: ProfileRequest, signal: AbortSignal, batch: { id: string; notes: { id: string; content: string }[]; codes: string[] }) {
  const res = await request(base + 'import/' + encodeURIComponent(batch.id), { method: 'PUT', signal, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ notes: batch.notes, codes: batch.codes }) })
  if (!res.ok) throw new TravelRequestError(res.status)
  if (res.status !== 204) throw new Error('Invalid import acknowledgement')
}