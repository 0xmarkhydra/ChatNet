import type { ProfileRequest } from './profile'
import { TravelRequestError } from '@/shared/api/travelCollections'
import {
  parsePassportAppearance,
  parsePassportPhotos,
  type PassportAppearance,
  type PassportPhoto,
  type PassportPhotoSlot,
} from '../utils/passportAppearance'
import type { MediaAttachment } from '@/shared/utils/media'
export { TravelRequestError } from '@/shared/api/travelCollections'

export type TravelVisibility = 'private' | 'counts' | 'details'
export type GeographyStatus = 'ready' | 'partial' | 'unavailable' | 'limit_exceeded' | 'hidden'
export type TravelVisit = { code: string; firstVisitedAt: string }
export type TravelTrip = {
  id: string; title: string; destination: string; startDate: string; endDate: string
  stops?: { id:string; name:string }[]
  cover?: { preset?: string; url?: string }
  /** Write only: a freshly uploaded image replaces the trip cover. */
  coverImage?: { storageRef: string; name: string; sizeBytes: number; contentType: string; kind: string }
  shared: boolean; current: boolean; lookingForCompanion: boolean
}
export type TravelBadgeLevel = { code: string; level: number; value: number; goals: number[] }
export type TravelPassport = {
  isOwner: boolean; visibility: TravelVisibility; geographyStatus: GeographyStatus
  catalogVersion: string; geographyVersion?: string; provincesVisited: number | null; provincesTotal: number | null
  countriesCount: number | null; tripsCount: number | null; tripsThisMonth: number | null
  provinces: TravelVisit[] | null; countries: TravelVisit[] | null
  trips: TravelTrip[] | null; currentTrip: TravelTrip | null; badges: string[] | null
  badgeLevels?: TravelBadgeLevel[] | null
  appearance?: PassportAppearance | null
  photos?: PassportPhoto[] | null
}
export type TravelCatalog = { version: string; provincesTotal: number; provinces: { code: string; name: string }[] }

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value)
const count = (value: unknown): number | null =>
  typeof value === 'number' && Number.isSafeInteger(value) && value >= 0 ? value : null
const visit = (value: unknown): value is TravelVisit =>
  isRecord(value) && typeof value.code === 'string' && typeof value.firstVisitedAt === 'string'
const trip = (value: unknown): value is TravelTrip =>
  isRecord(value) && ['id', 'title', 'destination', 'startDate', 'endDate'].every(key => typeof value[key] === 'string') &&
  (value.stops === undefined || (Array.isArray(value.stops) && value.stops.every(stop => isRecord(stop) && typeof stop.id === 'string' && typeof stop.name === 'string'))) &&
  ['shared', 'current', 'lookingForCompanion'].every(key => typeof value[key] === 'boolean')
const badgeLevel = (value: unknown): value is TravelBadgeLevel =>
  isRecord(value) && typeof value.code === 'string' && count(value.level) !== null && count(value.value) !== null &&
  Array.isArray(value.goals) && value.goals.length === 5 && value.goals.every(goal => count(goal) !== null) && Number(value.level) <= 5
const array = <T,>(value: unknown, valid: (item: unknown) => item is T): T[] | null =>
  Array.isArray(value) && value.every(valid) ? value : null

export function parseTravelPassport(raw: unknown, owner: boolean): TravelPassport {
  if (!isRecord(raw) || raw.isOwner !== owner || typeof raw.catalogVersion !== 'string' ||
    typeof raw.visibility !== 'string' || !['private', 'counts', 'details'].includes(raw.visibility) ||
    typeof raw.geographyStatus !== 'string' || !['ready', 'partial', 'unavailable', 'limit_exceeded', 'hidden'].includes(raw.geographyStatus)) {
    throw new Error('Invalid travel passport')
  }
  const visibility = raw.visibility as TravelVisibility
  const geographyStatus = raw.geographyStatus as GeographyStatus
  const visible = owner || visibility !== 'private'
  const details = owner || visibility === 'details'
  const resolved = visible && (geographyStatus === 'ready' || geographyStatus === 'partial')
  return {
    isOwner: owner, visibility, geographyStatus, catalogVersion: raw.catalogVersion,
    geographyVersion: typeof raw.geographyVersion === 'string' ? raw.geographyVersion : undefined,
    provincesVisited: resolved ? count(raw.provincesVisited) : null,
    provincesTotal: details && resolved ? count(raw.provincesTotal) : null,
    countriesCount: resolved ? count(raw.countriesCount) : null,
    tripsCount: visible ? count(raw.tripsCount) : null, tripsThisMonth: visible ? count(raw.tripsThisMonth) : null,
    provinces: details && resolved ? array(raw.provinces, visit) : null,
    countries: details && resolved ? array(raw.countries, visit) : null,
    trips: details ? array(raw.trips, trip)?.filter(item => owner || item.shared) ?? null : null,
    currentTrip: details && trip(raw.currentTrip) && (owner || raw.currentTrip.shared) ? raw.currentTrip : null,
    badges: details ? array(raw.badges, (value): value is string => typeof value === 'string') : null,
    badgeLevels: details && resolved ? array(raw.badgeLevels, badgeLevel) : null,
    appearance: visible ? parsePassportAppearance(raw.appearance) ?? null : null,
    photos: details ? parsePassportPhotos(raw.photos) ?? [] : null,
  }
}

export async function readTravelPassport(request: ProfileRequest, username: string, owner: boolean, signal: AbortSignal) {
  const response = await request('/api/feed/travel/passports/' + encodeURIComponent(username), { cache: 'no-store', signal })
  if (!response.ok) throw new TravelRequestError(response.status)
  return parseTravelPassport(await response.json(), owner)
}

export async function readTravelCatalog(request: ProfileRequest, signal: AbortSignal): Promise<TravelCatalog> {
  const response = await request('/api/feed/travel/catalog', { signal })
  if (!response.ok) throw new Error('Travel catalog unavailable')
  const raw: unknown = await response.json()
  if (!isRecord(raw) || typeof raw.version !== 'string' || !Array.isArray(raw.provinces)) throw new Error('Invalid catalog')
  const provinces = array(raw.provinces, (value): value is TravelCatalog['provinces'][number] =>
    isRecord(value) && typeof value.code === 'string' && typeof value.name === 'string')
  if (!provinces || count(raw.provincesTotal) !== provinces.length) throw new Error('Invalid catalog')
  return { version: raw.version, provincesTotal: provinces.length, provinces }
}

async function requireSuccess(response: Response) {
  if (!response.ok) throw new TravelRequestError(response.status)
  return response
}

export async function readTravelTrips(request: ProfileRequest, username: string, signal: AbortSignal, after?: string, filters?: { q?: string; year?: number }) {
  const query = new URLSearchParams({ limit: '20' })
  if (filters?.q) query.set('q', filters.q)
  if (filters?.year) query.set('year', String(filters.year))
  if (after) query.set('after', after)
  const response = await requireSuccess(await request('/api/feed/travel/passports/' + encodeURIComponent(username) + '/trips?' + query, { signal, cache: 'no-store' }))
  const raw: unknown = await response.json()
  if (!isRecord(raw)) throw new Error('Invalid trip page')
  const trips = array(raw.trips, trip)
  if (!trips || !(raw.nextCursor === null || typeof raw.nextCursor === 'string')) throw new Error('Invalid trip page')
  return { trips, nextCursor: raw.nextCursor }
}

export async function saveTravelTrip(request: ProfileRequest, value: TravelTrip, signal: AbortSignal, placeId?: string) {
  const response = await requireSuccess(await request('/api/feed/travel/me/trips/' + encodeURIComponent(value.id) + (placeId ? '?place=' + encodeURIComponent(placeId) : ''), {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({...value, stops:undefined}), signal,
  }))
  const raw: unknown = await response.json()
  if (!trip(raw) || raw.id !== value.id || raw.title !== value.title.trim() ||
      raw.destination !== value.destination.trim() || raw.startDate !== value.startDate ||
      raw.endDate !== value.endDate || raw.shared !== value.shared ||
      (raw.current && !value.current) || (raw.lookingForCompanion && (!value.lookingForCompanion || !raw.current))) {
    throw new Error('Invalid trip response')
  }
  return raw
}

export async function deleteTravelTrip(request: ProfileRequest, id: string, signal: AbortSignal) {
  const response = await requireSuccess(await request('/api/feed/travel/me/trips/' + encodeURIComponent(id), { method: 'DELETE', signal }))
  if (response.status !== 204) throw new Error('Invalid delete acknowledgement')
}

export async function saveTravelVisibility(request: ProfileRequest, visibility: TravelVisibility, signal: AbortSignal) {
  const response = await requireSuccess(await request('/api/feed/travel/me/settings', {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ visibility }), signal,
  }))
  const raw: unknown = await response.json()
  if (!isRecord(raw) || raw.visibility !== visibility) throw new Error('Invalid visibility response')
  return visibility
}

export async function savePassportAppearance(request: ProfileRequest, appearance: PassportAppearance, signal: AbortSignal) {
  const response = await requireSuccess(await request('/api/feed/travel/me/appearance', {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(appearance), signal,
  }))
  const parsed = parsePassportAppearance(await response.json())
  if (!parsed) throw new Error('Invalid passport appearance response')
  return parsed
}

export async function savePassportPhoto(
  request: ProfileRequest,
  slot: PassportPhotoSlot,
  image: MediaAttachment,
  caption: string,
  signal: AbortSignal,
): Promise<PassportPhoto> {
  const response = await requireSuccess(await request(`/api/feed/travel/me/photos/${slot}`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ image, caption: caption.trim() }),
    signal,
  }))
  const raw: unknown = await response.json()
  const parsed = parsePassportPhotos([raw])?.[0]
  if (!parsed || parsed.slot !== slot) throw new Error('Invalid passport photo response')
  return parsed
}

export async function deletePassportPhoto(request: ProfileRequest, slot: PassportPhotoSlot, signal: AbortSignal) {
  const response = await requireSuccess(await request(`/api/feed/travel/me/photos/${slot}`, {
    method: 'DELETE',
    signal,
  }))
  if (response.status !== 204) throw new Error('Invalid delete acknowledgement')
}

export async function setTripStop(request: ProfileRequest, tripId: string, placeId: string, add: boolean, signal: AbortSignal) {
  await requireSuccess(await request('/api/feed/travel/me/trips/' + encodeURIComponent(tripId) + '/places/' + encodeURIComponent(placeId), {
    method: add ? 'PUT' : 'DELETE', signal,
  }))
}
