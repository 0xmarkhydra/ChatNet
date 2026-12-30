import { readSnapshot } from '../../../shared/api/entityStore'

/** API request boundary for Contacts. Consumers own response parsing and UI state. */
export type ContactsRequest = (path: string, init?: RequestInit) => Promise<Response>

export async function listFriends(request: ContactsRequest, signal?: AbortSignal) {
  const response = await request('/api/friends', {
    cache: 'no-store', signal, headers: { Accept: 'application/json; profile=entities-v1' },
  })
  if (!response.ok) return response
  return Response.json(readSnapshot(await response.json(), 'friendConnections', 'friends'))
}

export function listFriendRequests(request: ContactsRequest, signal?: AbortSignal) {
  return request('/api/friends/requests', { cache: 'no-store', signal })
}

export function listContactMetadata(request: ContactsRequest, signal?: AbortSignal) {
  return request('/api/contacts', { cache: 'no-store', signal })
}

export function listFriendSuggestions(request: ContactsRequest, signal: AbortSignal) {
  return request('/api/users/suggestions', { signal })
}

export function searchFriendUsers(request: ContactsRequest, query: string, signal: AbortSignal) {
  return request(`/api/users/search?q=${encodeURIComponent(query)}`, { signal })
}

export function updateContactMetadata(
  request: ContactsRequest,
  id: number,
  metadata: { nickname: string; note: string; favorite: boolean },
) {
  return request(`/api/contacts/${id}`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(metadata),
  })
}

export function findDirectConversation(request: ContactsRequest, username: string) {
  return request(`/api/conversations?type=direct&q=${encodeURIComponent(username)}&limit=100`, {
    cache: 'no-store',
  })
}

export function updateFriendRelationship(
  request: ContactsRequest,
  id: number,
  relationship: 'accepted' | 'incoming' | 'outgoing' | 'none',
  removing: boolean,
) {
  const path = removing
    ? `/api/friends/${id}?direction=${relationship}`
    : relationship === 'incoming'
      ? `/api/friends/${id}/accept`
      : `/api/friends/${id}`
  return request(path, { method: removing ? 'DELETE' : 'POST' })
}

export function removeAcceptedFriend(request: ContactsRequest, id: number) {
  return request(`/api/friends/${id}?direction=accepted`, { method: 'DELETE' })
}

export function blockUser(request: ContactsRequest, id: number) {
  return request(`/api/users/${id}/block`, { method: 'POST' })
}

export function unblockUser(request: ContactsRequest, id: number) {
  return request(`/api/users/${id}/block`, { method: 'DELETE' })
}

export function listBlockedUsers(request: ContactsRequest, signal?: AbortSignal) {
  return request('/api/users/blocked', { signal })
}

export function reportUser(request: ContactsRequest, id: number, reason: string, details: string) {
  return request(`/api/users/${id}/report`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ reason, details }),
  })
}
