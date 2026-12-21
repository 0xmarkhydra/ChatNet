import type { ApiRequest } from '../types/api'

export class TravelRequestError extends Error {
  readonly status: number
  constructor(status: number) { super('Travel request failed'); this.status = status }
}

export type Collection = { id: string; title: string; shared: boolean }
export type TravelReference = { placeId: string | null; postId: number | null }
export type CollectionItem = TravelReference & { id: string; placeName?: string }
export type TravelPage<T> = { items: T[]; nextCursor: string | null }

const root = '/api/feed/travel'
export const collectionPath = (username: string) => root + '/passports/' + encodeURIComponent(username) + '/collections'
export const ownCollectionPath = (id: string) => root + '/me/collections/' + encodeURIComponent(id)
export const object = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null
const isCollection = (v: unknown): v is Collection => object(v) && typeof v.id === 'string' && typeof v.title === 'string' && typeof v.shared === 'boolean'
export const isItem = (v: unknown): v is CollectionItem => object(v) && typeof v.id === 'string' &&
  (v.placeId === null || typeof v.placeId === 'string') && (v.postId === null || Number.isSafeInteger(v.postId)) &&
  (v.placeName === undefined || typeof v.placeName === 'string')

export async function checked(request: ApiRequest, path: string, init: RequestInit) {
  const response = await request(path, { cache: 'no-store', ...init })
  if (!response.ok) throw new TravelRequestError(response.status)
  return response
}
export async function page<T>(request: ApiRequest, path: string, key: string, validate: (v: unknown) => v is T, signal: AbortSignal, after?: string, onPage?:(raw:Record<string,unknown>)=>void): Promise<TravelPage<T>> {
  const raw: unknown = await (await checked(request, path + (after ? '?after=' + encodeURIComponent(after) : ''), { signal })).json()
  if (!object(raw) || !(raw.nextCursor === null || typeof raw.nextCursor === 'string')) throw Error('Invalid travel page')
  const items = raw[key]
  if (!Array.isArray(items) || !items.every(validate)) throw Error('Invalid travel items')
  if(!signal.aborted)onPage?.(raw)
  return { items, nextCursor: raw.nextCursor }
}
export const readCollections = (request: ApiRequest, username: string, signal: AbortSignal, after?: string) =>
  page(request, collectionPath(username), 'collections', isCollection, signal, after)
export const readCollectionItems = (request: ApiRequest, username: string, id: string, signal: AbortSignal, after?: string) =>
  page(request, collectionPath(username) + '/' + encodeURIComponent(id) + '/items', 'items', isItem, signal, after)
export async function writeTravelResource(request: ApiRequest, path: string, value: unknown | null, signal: AbortSignal) {
  await checked(request, path, value === null ? { method: 'DELETE', signal } : {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(value), signal,
  })
}
