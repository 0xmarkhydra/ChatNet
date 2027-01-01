// @vitest-environment jsdom
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it } from 'vitest'
import { EntityStore } from '../../../shared/api/entityStore'
import { EntityStoreContext } from '../../../shared/context/EntityStoreContext'
import type { AppDataContext } from '../../../shared/types/api'
import type { Session } from '../../../shared/types/session'
import { useContactData } from './useContactData'

const entity = (revision: number, nickname: string, snapshot = false) => Response.json({
  schema: 'chatnet.entities.v1',
  object: { user: {4: {id: 4, version: 1, username: 'fixture', displayName: 'Fixture'}},
    contact: {4: {id: 4, version: revision + 1, nickname, note: '', favorite: false}} },
  ...(snapshot ? {has: {'contact:all': [4]}} : {changes: {'contact:all': {append: []}}}),
  meta: {revisions: {'contact:all': revision}, hasMore: false},
})

async function mountContacts() {
  const flag = globalThis as {IS_REACT_ACT_ENVIRONMENT?: boolean}
  const previous = flag.IS_REACT_ACT_ENVIRONMENT
  flag.IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host), store = new EntityStore()
  const session = {sessionId: 'revision-fixture'} as Session
  const sessionRef = {current: session}
  const reads: Array<{path: string; signal?: AbortSignal; resolve: (response: Response) => void}> = []
  const apiFetch = (path: string, init?: RequestInit): Promise<Response> => {
    if (path === '/api/v1/entities/contacts?sync=1&limit=100') return Promise.resolve(entity(1, 'one', true))
    if (path === '/api/v1/entities/friends/requests') return Promise.resolve(Response.json({
      has: {'friendConnections:requests': []}, object: {friendConnections: {}},
    }))
    if (path.startsWith('/api/v1/entities/contacts?sync=1&since=')) return new Promise(resolve => reads.push({path, signal: init?.signal ?? undefined, resolve}))
    throw new Error('Unexpected fixture route: ' + path)
  }
  let refresh!: () => Promise<void>
  function Probe() {
    const data = useContactData({session, sessionRef, apiFetch, setStatus: () => {}, setNotice: () => {}} as AppDataContext)
    useLayoutEffect(() => {refresh = data.refreshFriendConnections})
    return <span>{data.friends.map(friend => friend.id).join(',')}|{data.contactMetadata[4]?.nickname}</span>
  }
  function gap(revision: number) {
    window.dispatchEvent(new CustomEvent('chatnet:realtime-update', {
      detail: {sessionId: session.sessionId, data: JSON.stringify({type: 'contacts.resync', revision})},
    }))
  }
  await act(async () => root.render(<EntityStoreContext.Provider value={store}><Probe /></EntityStoreContext.Provider>))
  await act(async () => {await refresh()})
  expect(host.textContent).toBe('4|one')
  let mounted = true
  async function unmount() {
    if (!mounted) return
    mounted = false
    await act(async () => root.unmount())
    store.dispose()
  }
  async function dispose() {
    await unmount()
    host.remove()
    flag.IS_REACT_ACT_ENVIRONMENT = previous
  }
  const paths = () => reads.map(read => read.path)
  return {host, store, reads, paths, refresh, gap, unmount, dispose}
}

const since = (revision: number) => '/api/v1/entities/contacts?sync=1&since=' + revision

it.each([false, true])('catches up new revisions during a pending catch-up (ordinary refresh=%s)', async (ordinary) => {
  const fixture = await mountContacts()
  try {
    if (ordinary) await act(async () => { void fixture.refresh() })
    await act(async () => fixture.gap(3))
    expect(fixture.paths()).toEqual([since(1)])
    await act(async () => fixture.gap(5))
    await act(async () => fixture.reads[0].resolve(entity(3, 'three')))
    expect(fixture.paths()).toEqual([since(1), since(3)])
    await act(async () => fixture.gap(7))
    await act(async () => fixture.reads[1].resolve(entity(5, 'five')))
    expect(fixture.paths()).toEqual([since(1), since(3), since(5)])
    await act(async () => fixture.reads[2].resolve(entity(7, 'seven')))
    expect(fixture.store.getRevision('contact:all')).toBe(7)
    expect(fixture.host.textContent).toBe('4|seven')
    expect(fixture.reads).toHaveLength(3)
  } finally { await fixture.dispose() }
})

it('does not start a trailing read when the pending revision is already applied', async () => {
  const fixture = await mountContacts()
  try {
    await act(async () => fixture.gap(3))
    await act(async () => fixture.gap(5))
    await act(async () => fixture.reads[0].resolve(entity(5, 'five')))
    expect(fixture.paths()).toEqual([since(1)])
    expect(fixture.host.textContent).toBe('4|five')
    expect(fixture.store.getRevision('contact:all')).toBe(5)
  } finally { await fixture.dispose() }
})

it('does not loop when the server makes no progress and no new event arrives', async () => {
  const fixture = await mountContacts()
  try {
    await act(async () => fixture.gap(3))
    await act(async () => fixture.gap(5))
    for (let i = 0; i < 4; i++) {
      expect(fixture.reads).toHaveLength(i + 1)
      await act(async () => fixture.reads[i].resolve(entity(1, 'one')))
    }
    expect(fixture.paths()).toEqual([since(1), since(1), since(1), since(1)])
    expect(fixture.store.getRevision('contact:all')).toBe(1)
    expect(fixture.host.textContent).toBe('4|one')
  } finally { await fixture.dispose() }
})

it('a queued newer gap can recover a failed read without clearing the existing data', async () => {
  const fixture = await mountContacts()
  try {
    await act(async () => fixture.gap(3))
    await act(async () => fixture.gap(5))
    await act(async () => fixture.reads[0].resolve(Response.json({}, {status: 503})))
    expect(fixture.paths()).toEqual([since(1), since(1)])
    expect(fixture.host.textContent).toBe('4|one')
    await act(async () => fixture.reads[1].resolve(entity(5, 'five')))
    expect(fixture.host.textContent).toBe('4|five')
    expect(fixture.paths()).toEqual([since(1), since(1)])
  } finally { await fixture.dispose() }
})

it('logout or unmount prevents a queued gap from starting another read', async () => {
  const fixture = await mountContacts()
  try {
    await act(async () => fixture.gap(3))
    await act(async () => fixture.gap(5))
    await act(async () => fixture.reads[0].resolve(entity(3, 'three')))
    expect(fixture.paths()).toEqual([since(1), since(3)])
    await act(async () => fixture.gap(7))
    await fixture.unmount()
    expect(fixture.reads[1].signal?.aborted).toBe(true)
    await act(async () => fixture.reads[1].resolve(entity(5, 'five')))
    expect(fixture.paths()).toEqual([since(1), since(3)])
    expect(fixture.store.isClosed).toBe(true)
  } finally { await fixture.dispose() }
})
