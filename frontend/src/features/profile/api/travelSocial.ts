import { checked, object } from '@/shared/api/travelCollections'
import type { ProfileRequest } from './profile'
import type { Companion, JoinRequest, TravelSocial, TravelSocialChange } from './travelSocialTypes'

const path = (username: string | null, action: string, friends: string) =>
  '/api/feed/travel/' + (username === null ? 'me' : 'passports/' + encodeURIComponent(username)) + '/social' + action + (friends ? '?' + new URLSearchParams({ friends }) : '')
const list = <T,>(value: unknown, valid: (item: Record<string, unknown>) => boolean): value is T[] =>
  Array.isArray(value) && value.every(item => object(item) && valid(item))
const nullableString = (value: unknown) => value === null || typeof value === 'string'

export function parseTravelSocial(raw: unknown): TravelSocial {
  if (!object(raw) || !['none', 'sent', 'accepted'].includes(String(raw.join)) ||
    !list<JoinRequest>(raw.joinRequests, item => ['tripId', 'tripTitle', 'username', 'displayName'].every(key => typeof item[key] === 'string') && ['pending', 'accepted', 'later'].includes(String(item.status))) ||
    !list<Companion>(raw.companions, item => typeof item.username === 'string' && Number.isSafeInteger(item.trips)) ||
    !(raw.poll === null || (object(raw.poll) && typeof raw.poll.endsAt === 'string' && typeof raw.poll.open === 'boolean' && nullableString(raw.poll.myVote) && nullableString(raw.poll.draft) &&
      list(raw.poll.options, item => typeof item.id === 'string' && typeof item.place === 'string' && (item.votes === null || Number.isSafeInteger(item.votes)))))) {
    throw new Error('Invalid travel social response')
  }
  return raw as TravelSocial
}

/** A null username is the signed-in owner; `friends` is a comma separated list for the companions field. */
export async function readTravelSocial(request: ProfileRequest, username: string | null, friends: string, signal: AbortSignal) {
  return parseTravelSocial(await (await checked(request, path(username, '', friends), { signal })).json())
}

/** Every write answers with the full updated document. A null body deletes. */
export async function writeTravelSocial(request: ProfileRequest, username: string | null, friends: string, change: TravelSocialChange) {
  return parseTravelSocial(await (await checked(request, path(username, change.path, friends), change.body === null ? { method: 'DELETE' } : {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(change.body),
  })).json())
}
