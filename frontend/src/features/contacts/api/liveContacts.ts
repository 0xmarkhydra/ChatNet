import { EntityStore } from '../../../shared/api/entityStore'
import type { ContactsRequest } from './contacts'
import type { FriendConnection } from '../types'
import type { PersonalContactMetadata } from '../utils/contactMetadata'

const key = 'contact:all'
const presenceTtlMs = 60_000
type Presence = { online: boolean; offlineSince?: number; expiresAt: number }
type Row = Record<string, unknown>
type Envelope = {
  schema: string
  object: Record<string, Record<string, Row>>
  has?: Record<string, number[]>
  changes?: Record<string, { append: number[] }>
  removed?: Record<string, { id: number; version: number }[]>
  state?: Record<string, { online: boolean; offlineSince?: number; expiresAt?: string }>
  meta: { revisions: Record<string, number>; hasMore: boolean; nextCursor?: string }
}

// Short-lived presence never enters the versioned entity store.
export class LiveContacts {
  private presence = new Map<number, Presence>()
  private pendingRevision = 0

  constructor(private readonly store: EntityStore, private readonly now: () => number = Date.now) {}

  private presenceFor(id: number, now: number) {
    const value = this.presence.get(id)
    if (value && value.expiresAt <= now) {
      this.presence.delete(id)
      return undefined
    }
    return value
  }

  expirePresence() {
    const now = this.now()
    for (const [id, value] of this.presence) {
      if (value.expiresAt <= now) this.presence.delete(id)
    }
  }

  nextPresenceExpiry(): number | undefined {
    let next: number | undefined
    for (const value of this.presence.values()) {
      if (next === undefined || value.expiresAt < next) next = value.expiresAt
    }
    return next
  }

  private apply(envelope: Envelope, generation?: number) {
    const revision = envelope.meta?.revisions?.[key]
    if (envelope.schema !== 'chatnet.entities.v1' || !Number.isSafeInteger(revision) || revision < 0) return false
    if (revision < (this.store.getRevision(key) ?? 0)) return false
    const applied = generation === undefined
      ? (this.store.applyResponse(envelope), true)
      : this.store.applyListResponse(key, generation, envelope)
    if (!applied) return false
    for (const item of envelope.removed?.contact ?? []) this.presence.delete(item.id)
    const now = this.now()
    for (const [name, value] of Object.entries(envelope.state ?? {})) {
      const id = Number(name.slice('presence:'.length))
      if (!name.startsWith('presence:') || !Number.isSafeInteger(id) || id <= 0 || !value || typeof value.online !== 'boolean') continue
      // Older pilot payloads without an expiry get a bounded compatibility TTL.
      const advertised = value.expiresAt === undefined ? now + presenceTtlMs
        : typeof value.expiresAt === 'string' ? Date.parse(value.expiresAt) : NaN
      if (!Number.isFinite(advertised)) continue
      const expiresAt = Math.min(advertised, now + presenceTtlMs)
      if (expiresAt <= now) this.presence.delete(id)
      else {
        const since = value.offlineSince
        const offlineSince = typeof since === 'number' && Number.isSafeInteger(since) && since >= 0 ? since : undefined
        this.presence.set(id, { online: value.online, offlineSince, expiresAt })
      }
    }
    return true
  }

  receive(event: Row) {
    const revision = event.revision
    if (!Number.isSafeInteger(revision) || (revision as number) < 0) return false
    this.pendingRevision = Math.max(this.pendingRevision, revision as number)
    const current = this.store.getRevision(key)
    if (current === undefined) return false
    if ((revision as number) <= current) return true
    if (event.type !== 'contacts.changed' || revision !== current + 1 || !event.entities) return false
    if ((event.entities as Envelope).meta?.revisions?.[key] !== revision) return false
    try { return this.apply(event.entities as Envelope) } catch { return false }
  }

  async sync(request: ContactsRequest, signal: AbortSignal) {
    const active = () => !signal.aborted && !this.store.isClosed
    if (!active()) return false
    const generation = this.store.beginList(key)
    const fetchPage = async (query: string) => {
      const response = await request('/api/v1/entities/contacts?sync=1&' + query, { cache: 'no-store', signal })
      if (!active() || response.status === 404) return null
      if (response.status === 400) {
        const error = await response.json().catch(() => null) as { code?: string } | null
        if (error?.code === 'CURSOR_EXPIRED') throw new Error('contacts-expired')
      }
      if (!response.ok) throw new Error('Cannot load contacts')
      const data = await response.json() as Envelope
      if (data.schema !== 'chatnet.entities.v1' || !Number.isSafeInteger(data.meta?.revisions?.[key]))
        throw new Error('Invalid contacts response')
      return data
    }
    const snapshot = async () => {
      let page = await fetchPage('limit=100')
      if (!page || !active()) return false
      const combined = { ...page, object: { user: {}, contact: {} }, has: { [key]: [] as number[] }, state: {} } as Envelope
      const revision = page.meta.revisions[key]
      const cursors = new Set<string>()
      for (;;) {
        if (page.meta.revisions[key] !== revision) throw new Error('contacts-expired')
        const first = cursors.size === 0
        const replacement = page.has?.[key], change = page.changes?.[key]
        const ids = first ? replacement : change?.append
        if (!Array.isArray(ids) || (first ? change !== undefined
          : replacement !== undefined || !change || Object.keys(change).length !== 1)) {
          throw new Error('Invalid contacts page')
        }
        combined.has![key].push(...ids)
        for (const kind of ['user', 'contact']) Object.assign(combined.object[kind], page.object[kind])
        Object.assign(combined.state!, page.state)
        if (!page.meta.hasMore) break
        const cursor = page.meta.nextCursor
        if (!cursor || cursors.has(cursor)) throw new Error('Invalid contacts cursor')
        cursors.add(cursor)
        page = await fetchPage('limit=100&cursor=' + encodeURIComponent(cursor))
        if (!active()) return false
        if (!page) throw new Error('contacts-expired')
      }
      if (!active()) return false
      const next = new Set(combined.has![key])
      const removed = (this.store.getList(key) ?? []).filter(id => !next.has(id))
      if (removed.length) combined.removed = { contact: removed.map(id => ({ id, version: revision + 1 })) }
      return this.apply(combined, generation)
    }
    let revision = this.store.getRevision(key)
    try {
      if (revision === undefined) {
        if (!await snapshot()) return false
      } else {
        const delta = await fetchPage('since=' + revision)
        if (!delta) return false
        if (!active()) return false
        if (!this.apply(delta, generation) && (this.store.getRevision(key) ?? -1) < delta.meta.revisions[key]) return false
      }
    } catch (error) {
      if (!active()) return false
      if (!(error instanceof Error) || error.message !== 'contacts-expired') throw error
      if (!await snapshot()) return false
    }
    revision = this.store.getRevision(key)
    if (revision !== undefined && this.pendingRevision > revision && active()) {
      const delta = await fetchPage('since=' + revision)
      if (delta && active()) this.apply(delta, generation)
    }
    return active()
  }

  updatePresence(friends: Row[]) {
    let changed = false
    const now = this.now()
    for (const friend of friends) {
      if (!Number.isSafeInteger(friend.id) || (friend.id as number) <= 0 || typeof friend.online !== 'boolean') continue
      const id = friend.id as number
      const since = friend.offlineSince
      const offlineSince = typeof since === 'number' && Number.isSafeInteger(since) && since >= 0 ? since : undefined
      const previous = this.presenceFor(id, now)
      const expiresAt = now + presenceTtlMs
      if (previous && previous.online === friend.online && previous.offlineSince === offlineSince) {
        previous.expiresAt = expiresAt
        continue
      }
      this.presence.set(id, { online: friend.online, offlineSince, expiresAt })
      changed = true
    }
    return changed
  }

  // Presence does not modify list membership or durable contact metadata.
  projectPresence(friends: FriendConnection[]) {
    let next: FriendConnection[] | undefined
    const now = this.now()
    for (let index = 0; index < friends.length; index++) {
      const friend = friends[index]
      const online = this.presenceFor(friend.id, now)?.online ?? false
      if (friend.online !== online) {
        next ??= friends.slice()
        next[index] = { ...friend, online }
      }
    }
    return next ?? friends
  }

  project() {
    const friends: FriendConnection[] = []
    const metadata: Record<number, PersonalContactMetadata> = {}
    const now = this.now()
    for (const id of this.store.getList(key) ?? []) {
      const user = this.store.get('user', id), contact = this.store.get('contact', id)
      if (!user || !contact || typeof user.username !== 'string' || typeof user.displayName !== 'string')
        throw new Error('Invalid contact entity')
      const presence = this.presenceFor(id, now)
      friends.push({ id, username: user.username, displayName: user.displayName, online: presence?.online ?? false,
        status: 'accepted', updatedAt: typeof contact.updatedAt === 'string' ? contact.updatedAt : '' })
      metadata[id] = { nickname: String(contact.nickname ?? ''), note: String(contact.note ?? ''), favorite: contact.favorite === true }
    }
    return { friends, metadata }
  }
}
