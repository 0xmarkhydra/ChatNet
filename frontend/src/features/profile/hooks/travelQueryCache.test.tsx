// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import type { Session } from '@/shared/types/session'
import { clearTravelQueryCache, TRAVEL_FRESH_MS } from './travelQueryCache'
import { useTravelPassport } from './useTravelPassport'
import { useTravelResources } from './useTravelResources'
import { useTravelInvalidation } from './useTravelInvalidation'
import { TravelRequestError } from '../api/travelPassport'

const account = (id: number): Session => ({ sessionId: 'cache-session-' + id, token: 'fixture', user: { id, username: 'owner' + id, displayName: 'Owner', email: '' } })
const passport = (countriesCount: number) => ({ isOwner: true, catalogVersion: 'test', visibility: 'details', geographyStatus: 'ready', countriesCount, tripsCount: 0 })
const deferred = <T,>() => {
  let resolve!: (value: T) => void
  const promise = new Promise<T>(done => { resolve = done })
  return { promise, resolve }
}
afterEach(() => { clearTravelQueryCache(); vi.restoreAllMocks(); vi.useRealTimers(); vi.unstubAllGlobals() })

it('restores the passport on remount, skips fresh requests, keeps data during refresh, and drops access-denied data', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const session = account(1)
  const sessionRef = { current: session }
  const next = deferred<Response>()
  const request = vi.fn<(_: string, init?: RequestInit) => Promise<Response>>()
    .mockResolvedValueOnce(Response.json(passport(3)))
    .mockImplementationOnce(() => next.promise)
    .mockResolvedValueOnce(new Response(null, { status: 403 }))
  let state!: ReturnType<typeof useTravelPassport>
  function View({ revision }: { revision: string }) {
    state = useTravelPassport({ request, username: session.user.username, sessionKey: session.sessionId, owner: true, enabled: true, revision })
    return null
  }
  const render = (visible: boolean, revision = '1') => act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef }}>{visible && <View revision={revision}/>}</SessionContext.Provider>))
  try {
    await render(true)
    expect(state.data?.countriesCount).toBe(3)
    await render(false)
    await render(true)
    expect(request).toHaveBeenCalledTimes(1)
    expect(state.busy).toBe(false)
    expect(state.data?.countriesCount).toBe(3)
    await render(true, '2')
    expect(request).toHaveBeenCalledTimes(2)
    expect(state.busy).toBe(true)
    expect(state.data?.countriesCount).toBe(3)
    await act(async () => next.resolve(Response.json(passport(4))))
    expect(state.data?.countriesCount).toBe(4)
    await act(async () => state.retry())
    expect(state.data).toBeNull()
    expect(state.error).toBe(true)
  } finally { await act(async () => root.unmount()) }
})

it('restores paginated resources after unmount, revalidates stale snapshots, and never shares accounts', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  let session = account(1)
  const sessionRef = { current: session }
  type Row = { id: string }
  let state!: ReturnType<typeof useTravelResources<Row>>
  const load = vi.fn(async (_signal: AbortSignal, after?: string) => ({
    items: [{ id: session.user.username + (after ? '-second' : '-first') }], nextCursor: after ? null : 'next',
  }))
  function View({ user }: { user: Session }) {
    state = useTravelResources(load, undefined, 'resources', { username: user.user.username, key: 'test-collection' })
    return null
  }
  const render = (visible: boolean) => act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef }}>{visible && <View key={session.sessionId} user={session}/>}</SessionContext.Provider>))
  try {
    await render(true)
    await act(async () => state.more())
    expect(state.items.map(v => v.id)).toEqual(['owner1-first', 'owner1-second'])
    await render(false)
    await render(true)
    expect(load).toHaveBeenCalledTimes(2)
    expect(state.items).toHaveLength(2)
    expect(state.loading).toBe(false)
    await render(false)
    window.dispatchEvent(new CustomEvent('chatnet:travel-updated', { detail: { sessionId: session.sessionId, scope: 'resources' } }))
    await render(true)
    expect(load).toHaveBeenCalledTimes(4)
    expect(state.items).toHaveLength(2)
    await render(false)
    session = account(2)
    sessionRef.current = session
    await render(true)
    expect(state.items.map(v => v.id)).toEqual(['owner2-first'])
    expect(load).toHaveBeenCalledTimes(5)
    await render(false)
    clearTravelQueryCache()
    await render(true)
    expect(load).toHaveBeenCalledTimes(6)
    load.mockRejectedValueOnce(new TravelRequestError(403))
    await act(async () => state.reload())
    expect(state.items).toEqual([])
    expect(state.error).toBe(true)
  } finally { await act(async () => root.unmount()) }
})

it('does not refresh on quick browser tab switches but refreshes after freshness expires or a real invalidation', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.useFakeTimers()
  const visibility = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  const root = createRoot(document.createElement('div'))
  const session = account(1)
  const sessionRef = { current: session }
  const refresh = vi.fn()
  function View() { useTravelInvalidation(true, false, ['posts'], refresh); return null }
  const tick = (ms: number) => act(async () => { vi.advanceTimersByTime(ms) })
  const resume = () => {
    visibility.mockReturnValue('hidden')
    document.dispatchEvent(new Event('visibilitychange'))
    visibility.mockReturnValue('visible')
    document.dispatchEvent(new Event('visibilitychange'))
  }
  try {
    await act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef }}><View/></SessionContext.Provider>))
    resume()
    await tick(500)
    expect(refresh).not.toHaveBeenCalled()
    await tick(TRAVEL_FRESH_MS)
    resume()
    await tick(500)
    expect(refresh).toHaveBeenCalledTimes(1)
    window.dispatchEvent(new CustomEvent('chatnet:travel-updated', { detail: { sessionId: session.sessionId, scope: 'posts' } }))
    await tick(500)
    expect(refresh).toHaveBeenCalledTimes(2)
  } finally { await act(async () => root.unmount()) }
})
