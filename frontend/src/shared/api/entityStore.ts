type Json = Record<string, unknown>
type Row = Readonly<Json & { id: number; version: number }>

function check(ok: unknown): asserts ok {
  if (!ok) throw new TypeError('Invalid entity response')
}
function record(value: unknown): Json {
  check(value && typeof value === 'object' && !Array.isArray(value))
  return value as Json
}
function number(value: unknown): number {
  check(typeof value === 'number' && Number.isSafeInteger(value) && value > 0)
  return value
}
function ids(value: unknown) {
  check(Array.isArray(value))
  const result = value.map(number)
  check(new Set(result).size === result.length)
  return result
}
function name(value: string) {
  check(/^[A-Za-z][A-Za-z0-9_]*$/.test(value))
  return value
}

// Viewer-specific snapshots have no revision. Never mix them into the live store.
export function readSnapshot(value: unknown, kind: string, list: string) {
  if (Array.isArray(value)) return value
  const data = record(value)
  const rows = record(record(data.object)[kind])
  const order = ids(record(data.has)[kind + ':' + list])
  check(Object.keys(rows).length === order.length)
  return order.map(id => {
    const row = record(rows[id])
    check(row.id === id)
    return row
  })
}

// One instance per authenticated session. Existing API adapters own HTTP and retries.
export class EntityStore {
  private rows = new Map<string, Row>()
  private deleted = new Map<string, number>()
  private lists = new Map<string, readonly number[]>()
  private revisions = new Map<string, number>()
  private generations = new Map<string, number>()
  private listeners = new Set<() => void>()
  private closed = false

  get isClosed() { return this.closed }
  get(kind: string, id: number) { return this.rows.get(kind + ':' + id) }
  getMany(kind: string, keys: readonly number[]) { return keys.map(id => this.get(kind, id)) }
  getList(key: string) { return this.lists.get(key) }
  getRevision(key: string) { return this.revisions.get(key) }
  beginList(key: string) {
    check(!this.closed)
    const generation = (this.generations.get(key) ?? 0) + 1
    this.generations.set(key, generation)
    return generation
  }
  applyListResponse(key: string, generation: number, value: unknown) {
    if (this.closed || this.generations.get(key) !== generation) return false
    this.applyResponse(value)
    return true
  }
  watch = (notify: () => void) => {
    check(!this.closed)
    this.listeners.add(notify)
    return () => { this.listeners.delete(notify) }
  }
  dispose() {
    this.closed = true
    this.rows.clear()
    this.deleted.clear()
    this.lists.clear()
    this.revisions.clear()
    this.generations.clear()
    this.listeners.clear()
  }

  applyResponse(value: unknown) {
    check(!this.closed)
    const data = record(value)
    check(data.schema === undefined || data.schema === 'chatnet.entities.v1')
    check(!('error' in data) && ['has', 'object', 'changes', 'removed'].some(k => k in data))
    let rows = this.rows, deleted = this.deleted, lists = this.lists
    let revisions = this.revisions
    const stale = new Set<string>()
    // Copy a map only on its first write; a rejected response cannot mutate live state.
    const writeRows = () => rows === this.rows ? (rows = new Map(rows)) : rows
    const writeDeleted = () => deleted === this.deleted ? (deleted = new Map(deleted)) : deleted
    const writeLists = () => lists === this.lists ? (lists = new Map(lists)) : lists
    const writeRevisions = () => revisions === this.revisions ? (revisions = new Map(revisions)) : revisions
    const incomingRevisions = record(record(data.meta ?? {}).revisions ?? {})
    for (const [key, revision] of Object.entries(incomingRevisions)) {
      check(typeof revision === 'number' && Number.isSafeInteger(revision) && revision >= 0)
      if (revision < (revisions.get(key) ?? 0)) stale.add(key)
      // An unknown list cannot apply a delta. Its revision must remain unknown.
      else if (key in record(data.has ?? {}) ||
               (key in record(data.changes ?? {}) && lists.has(key))) writeRevisions().set(key, revision)
    }
    const section = (key: string) => Object.entries(record(key in data ? data[key] : {}))
    for (const [kind, group] of section('object')) {
      for (const [key, item] of Object.entries(record(group))) {
        const row = record(item), id = number(row.id), version = number(row.version)
        check(key === String(id))
        const ref = name(kind) + ':' + id
        if (version <= (rows.get(ref)?.version ?? deleted.get(ref) ?? 0)) continue
        if (deleted.has(ref)) writeDeleted().delete(ref)
        writeRows().set(ref, Object.freeze({ ...row, id, version }))
      }
    }
    const has = section('has')
    for (const [key, list] of has) {
      const next = ids(list)
      if (!stale.has(key)) writeLists().set(key, Object.freeze(next))
    }
    const changes = section('changes')
    for (const [key, change] of changes) {
      const delta = record(change)
      check(Object.keys(delta).length === 1 && !(key in record(data.has ?? {})))
      const [op, values] = Object.entries(delta)[0]
      check(['append', 'prepend', 'remove'].includes(op))
      const incoming = ids(values), current = lists.get(key)
      if (!current || stale.has(key) || incoming.length === 0) continue
      const set = new Set(incoming)
      writeLists().set(key, Object.freeze(op === 'remove' ? current.filter(id => !set.has(id))
        : [...new Set(op === 'append' ? [...current, ...incoming] : [...incoming, ...current])]))
    }
    let acceptedRemoval = false
    const removed = section('removed')
    for (const [kind, group] of removed) {
      check(Array.isArray(group))
      for (const item of group) {
        const row = record(item), id = number(row.id), version = number(row.version)
        const ref = name(kind) + ':' + id
        if (version <= (deleted.get(ref) ?? rows.get(ref)?.version ?? 0)) continue
        acceptedRemoval = true
        if (rows.has(ref)) writeRows().delete(ref)
        writeDeleted().set(ref, version)
      }
    }
    // Only a changed membership or an accepted tombstone can invalidate lists.
    if (lists !== this.lists || acceptedRemoval) {
      for (const [key, list] of lists) {
        const kind = name(key.split(':')[0])
        check(key.length > kind.length + 1)
        let kept: number[] | undefined
        for (let i = 0; i < list.length; i++) {
          const id = list[i], ref = kind + ':' + id
          if (deleted.size && deleted.has(ref)) {
            kept ??= list.slice(0, i)
          } else {
            check(rows.has(ref))
            kept?.push(id)
          }
        }
        if (kept) writeLists().set(key, Object.freeze(kept))
      }
    }
    this.rows = rows
    this.deleted = deleted
    this.lists = lists
    this.revisions = revisions
    for (const notify of this.listeners) notify()
  }
}

// Bind to a feature's authenticated request, never to a URL from response data.
type Action = 'getList' | 'get' | 'getMany' | 'create' | 'update' | 'remove' | 'sync'
export class EntityClient {
  constructor(
    readonly store: EntityStore,
    private readonly request: (action: Action, input: Json) => Promise<unknown>,
  ) {}

  async remote(action: Action, input: Json) {
    check(!this.store.isClosed)
    const response = await this.request(action, input)
    this.store.applyResponse(response)
    return response
  }
  getList(query: Json) { return this.remote('getList', query) }
  get(id: number) { return this.remote('get', { id: number(id) }) }
  getMany(keys: number[]) { return this.remote('getMany', { ids: ids(keys) }) }
  create(data: Json) { return this.remote('create', { data }) }
  update(id: number, data: Json) { return this.remote('update', { id: number(id), data }) }
  remove(id: number) { return this.remote('remove', { id: number(id) }) }
  sync(cursor: string) { return this.remote('sync', { cursor }) }
}
