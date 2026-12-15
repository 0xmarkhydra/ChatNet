// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useAppRealtime } from './useAppRealtime'
import type { Session } from '../../shared/types/session'

const globals = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
const previousAct = globals.IS_REACT_ACT_ENVIRONMENT
class TestEventSource {
  static instances: TestEventSource[] = []
  onopen: (() => void) | null = null
  onerror: (() => void) | null = null
  closed = false
  constructor(_url: string) { TestEventSource.instances.push(this) }
  addEventListener(_name: string, _listener: EventListener) {}
  close() { this.closed = true }
}
beforeEach(() => {
  globals.IS_REACT_ACT_ENVIRONMENT = true
  TestEventSource.instances = []
  vi.stubGlobal('EventSource', TestEventSource)
})
afterEach(() => {
  globals.IS_REACT_ACT_ENVIRONMENT = previousAct
  vi.unstubAllGlobals()
  vi.restoreAllMocks()
})

async function setup() {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const session: Session = {
    token: 'token-A', sessionId: 'A',
    user: { id: 1, email: 'a@test.invalid', username: 'A', displayName: 'A' },
  }
  const sessionRef = { current: session }
  const events: string[] = []
  const listener = (event: Event) => {
    events.push((event as CustomEvent<{ sessionId: string }>).detail.sessionId)
  }
  window.addEventListener('chatnet:sse-reconnected', listener)
  const opts = {
    session, sessionRef,
    refreshConversations: vi.fn(async () => {}),
    refreshPosts: vi.fn(async () => {}),
    refreshStories: vi.fn(async () => {}),
    refreshFriendConnections: vi.fn(async () => {}),
    reconcileConversationMemberships: vi.fn(async () => {}),
    setStatus: vi.fn(),
    checkSession: vi.fn(async () => true),
    membershipSyncSequence: { current: 0 }, membershipEventSequence: { current: 0 },
    refreshCategoryConversations: vi.fn(),
  } as unknown as Parameters<typeof useAppRealtime>[0]
  function Probe() { useAppRealtime(opts); return null }
  await act(async () => { root.render(createElement(Probe)) })
  const transport = TestEventSource.instances[0]
  if (!transport) throw new Error('EventSource not constructed')
  return {
    events, transport, opts,
    async close() {
      await act(async () => { root.unmount() })
      window.removeEventListener('chatnet:sse-reconnected', listener)
      host.remove()
    },
  }
}

describe('SSE reconnect backfill signal', () => {
  it('does not refetch history on initial open but signals on actual reopen', async () => {
    const app = await setup()
    try {
      await act(async () => app.transport.onopen?.())
      expect(app.events).toEqual([])
      await act(async () => app.transport.onopen?.())
      expect(app.events).toEqual(['A'])
    } finally { await app.close() }
  })

  it('signals on the first successful open after an initial connection error', async () => {
    const app = await setup()
    try {
      await act(async () => app.transport.onerror?.())
      await act(async () => app.transport.onopen?.())
      expect(app.events).toEqual(['A'])
    } finally { await app.close() }
  })

  it('does not signal from an old session or after cleanup', async () => {
    const app = await setup()
    try {
      await act(async () => app.transport.onopen?.())
      await app.close()
      await act(async () => app.transport.onopen?.())
      expect(app.events).toEqual([])
      expect(app.transport.closed).toBe(true)
    } finally {
      if (!app.transport.closed) await app.close()
    }
  })
})

it('coalesces passive membership refreshes in flight but starts a fresh scan after membership changes or SSE reconnect', async () => {
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  const app = await setup()
  const reconcile = vi.mocked(app.opts.reconcileConversationMemberships)
  const pending: Array<() => void> = []
  reconcile.mockImplementation(() => {
    app.opts.membershipSyncSequence.current++
    return new Promise<void>(resolve => { pending.push(resolve) })
  })
  try {
    await act(async () => app.transport.onopen?.())
    await act(async () => {
      for (let i = 0; i < 10; i++) {
        window.dispatchEvent(new Event('online'))
        document.dispatchEvent(new Event('visibilitychange'))
      }
    })
    expect(reconcile).toHaveBeenCalledTimes(1)
    app.opts.membershipEventSequence.current++
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(reconcile).toHaveBeenCalledTimes(2)
    await act(async () => pending[0]())
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(reconcile).toHaveBeenCalledTimes(2)
    await act(async () => app.transport.onopen?.())
    expect(reconcile).toHaveBeenCalledTimes(3)
    await act(async () => { pending[1](); pending[2]() })
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(reconcile).toHaveBeenCalledTimes(4)
  } finally {
    await app.close()
    await act(async () => pending.forEach(resolve => resolve()))
  }
})
