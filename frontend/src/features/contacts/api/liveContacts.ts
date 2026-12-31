import { EntityStore } from '../../../shared/api/entityStore'
import type { ContactsRequest } from './contacts'
import type { FriendConnection } from '../types'
import type { PersonalContactMetadata } from '../utils/contactMetadata'

const key = 'contact:all'
type Row = Record<string, unknown>
type Envelope = {
  schema: string
  object: Record<string, Record<string, Row>>
  has?: Record<string, number[]>
  changes?: Record<string, { append: number[] }>
  removed?: Record<string, { id: number; version: number }[]>
  state?: Record<string, { online: boolean; offlineSince?: number }>
  meta: { revisions: Record<string, number>; hasMore: boolean; nextCursor?: string }
}

// Short-lived presence never enters the versioned entity store.
export class LiveContacts {
  private presence = new Map<number, { online: boolean; offlineSince?: number }>()
  private pendingRevision = 0

  constructor(private readonly store: EntityStore) {}

  private apply(envelope: Envelope, generation?: number) {
    const revision = envelope.meta?.revisions?.[key]
    if (envelope.schema !== 'chatnet.entities.v1' || !Number.isSafeInteger(revision) || revision < 0) return false
    if (revision < (this.store.getRevision(key) ?? 0)) return false
    const applied = generation === undefined
      ? (this.store.applyResponse(envelope), true)
      : this.store.applyListResponse(key, generation, envelope)
    if (!applied) return false
    for (const item of envelope.removed?.contact ?? []) this.presence.delete(item.id)
    for (const [name, value] of Object.entries(envelope.state ?? {})) {
      const id = Number(name.slice('presence:'.length))
      if (name.startsWith('presence:') && Number.isSafeInteger(id) && typeof value.online === 'boolean')
        this.presence.set(id, value)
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
    const generation = this.store.beginList(key)
    const fetchPage = async (query: string) => {
      const response = await request('/api/v1/entities/contacts?sync=1&' + query, { cache: 'no-store', signal })
      if (response.status === 404) return null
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
      if (!page) return false
      if (!page.has?.[key]) throw new Error('Invalid contacts snapshot')
      const combined = { ...page, object: { user: {}, contact: {} }, has: { [key]: [] as number[] }, state: {} } as Envelope
      const revision = page.meta.revisions[key]
      const cursors = new Set<string>()
      for (;;) {
        if (page.meta.revisions[key] !== revision) throw new Error('contacts-expired')
        const ids = page.has?.[key] ?? page.changes?.[key]?.append
        if (!Array.isArray(ids)) throw new Error('Invalid contacts page')
        combined.has![key].push(...ids)
        for (const kind of ['user', 'contact']) Object.assign(combined.object[kind], page.object[kind])
        Object.assign(combined.state!, page.state)
        if (!page.meta.hasMore) break
        const cursor = page.meta.nextCursor
        if (!cursor || cursors.has(cursor)) throw new Error('Invalid contacts cursor')
        cursors.add(cursor)
        page = await fetchPage('limit=100&cursor=' + encodeURIComponent(cursor))
        if (!page) throw new Error('contacts-expired')
      }
      if (signal.aborted) return false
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
        if (signal.aborted) return false
        if (!this.apply(delta, generation) && (this.store.getRevision(key) ?? -1) < delta.meta.revisions[key]) return false
      }
    } catch (error) {
      if (!(error instanceof Error) || error.message !== 'contacts-expired') throw error
      if (!await snapshot()) return false
    }
    revision = this.store.getRevision(key)
    if (revision !== undefined && this.pendingRevision > revision && !signal.aborted) {
      const delta = await fetchPage('since=' + revision)
      if (delta && !signal.aborted) this.apply(delta, generation)
    }
    return !signal.aborted && !this.store.isClosed
  }

  updatePresence(friends: Row[]) {
    let changed = false
    for (const friend of friends) {
      if (!Number.isSafeInteger(friend.id) || typeof friend.online !== 'boolean') continue
      const id = friend.id as number
      const offlineSince = friend.offlineSince as number | undefined
      const previous = this.presence.get(id)
      if (previous?.online === friend.online && previous.offlineSince === offlineSince) continue
      this.presence.set(id, { online: friend.online, offlineSince })
      changed = true
    }
    return changed
  }

  // Presence does not modify list membership or durable contact metadata.
  projectPresence(friends: FriendConnection[]) {
    let next: FriendConnection[] | undefined
    for (let index = 0; index < friends.length; index++) {
      const friend = friends[index]
      const online = this.presence.get(friend.id)?.online ?? false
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
    for (const id of this.store.getList(key) ?? []) {
      const user = this.store.get('user', id), contact = this.store.get('contact', id)
      if (!user || !contact || typeof user.username !== 'string' || typeof user.displayName !== 'string')
        throw new Error('Invalid contact entity')
      const presence = this.presence.get(id)
      friends.push({ id, username: user.username, displayName: user.displayName, online: presence?.online ?? false,
        status: 'accepted', updatedAt: typeof contact.updatedAt === 'string' ? contact.updatedAt : '' })
      metadata[id] = { nickname: String(contact.nickname ?? ''), note: String(contact.note ?? ''), favorite: contact.favorite === true }
    }
    return { friends, metadata }
  }
}
