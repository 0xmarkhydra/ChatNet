// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useAppRealtime } from './useAppRealtime'
import type { Session } from '../../shared/types/session'
import wireFixtures from '../../../../testdata/sse/phase1.json'

const globals = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
const previousAct = globals.IS_REACT_ACT_ENVIRONMENT
class TestEventSource {
  static instances: TestEventSource[] = []
  onopen: (() => void) | null = null
  onerror: (() => void) | null = null
  closed = false
  constructor(readonly url: string) { TestEventSource.instances.push(this) }
  private readonly target = new EventTarget()
  addEventListener(name: string, listener: EventListener) {
    this.target.addEventListener(name, listener)
  }
  replay(wire: string) {
    // Test adapter for this fixture subset only: complete LF-delimited
    // records with one data line each, and optional event/comment lines.
    for (const frame of wire.split('\n\n').slice(0, -1)) {
      const lines = frame.split('\n')
      const data = lines.find(line => line.startsWith('data: '))
      if (!data) continue
      const event = lines.find(line => line.startsWith('event: '))
      const id = lines.find(line => line.startsWith('id: '))
      this.target.dispatchEvent(new MessageEvent(event?.slice(7) ?? 'message', {
        data: data.slice(6), lastEventId: id?.slice(4) ?? '',
      }))
    }
  }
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
    expireSession: vi.fn(),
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
  it('resumes after the applied frame and reconciles when the server requests resync', async () => {
    vi.useFakeTimers()
    const app = await setup()
    try {
      await act(async () => app.transport.replay('id: 123-1\nevent: update\ndata: {"type":"conversation.typing"}\n\n'))
      await act(async () => { app.transport.onerror?.(); await vi.advanceTimersByTimeAsync(2000) })
      const resumed = TestEventSource.instances[1]
      expect(resumed.url).toContain('after=123-1')
      await act(async () => resumed.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      expect(app.opts.refreshConversations).toHaveBeenCalled()
      await act(async () => { resumed.onerror?.(); await vi.advanceTimersByTimeAsync(2000) })
      expect(TestEventSource.instances[2].url).toContain('after=124-0')
    } finally { await app.close(); vi.useRealTimers() }
  })
  it('ignores a resync that finishes during the reconnect delay', async () => {
    vi.useFakeTimers()
    const app = await setup()
    let finish!: () => void
    vi.mocked(app.opts.reconcileConversationMemberships).mockReturnValueOnce(
      new Promise<void>(resolve => { finish = resolve }),
    )
    try {
      await act(async () => app.transport.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      await act(async () => app.transport.onerror?.())
      await act(async () => finish())
      await act(async () => vi.advanceTimersByTimeAsync(2000))
      expect(TestEventSource.instances[1].url).toContain('after=0-0')
    } finally { await app.close(); vi.useRealTimers() }
  })

  it.each(['resolve', 'reject'] as const)('ignores a superseded resync that completes with %s', async (outcome) => {
    vi.useFakeTimers()
    const app = await setup()
    let completeOld!: () => void
    let finishCurrent!: () => void
    vi.mocked(app.opts.reconcileConversationMemberships)
      .mockReturnValueOnce(new Promise<void>((resolve, reject) => {
        completeOld = outcome === 'resolve' ? resolve : () => reject(new Error('old refresh failed'))
      }))
      .mockReturnValueOnce(new Promise<void>(resolve => { finishCurrent = resolve }))
    try {
      await act(async () => app.transport.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      await act(async () => app.transport.replay('id: 125-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      await act(async () => completeOld())
      expect(app.transport.closed).toBe(false)
      await act(async () => app.transport.replay('id: 126-0\nevent: update\ndata: {"type":"conversation.typing"}\n\n'))
      await act(async () => app.transport.onerror?.())
      await act(async () => finishCurrent())
      await act(async () => vi.advanceTimersByTimeAsync(2000))
      expect(TestEventSource.instances[1].url).toContain('after=0-0')
    } finally { await app.close(); vi.useRealTimers() }
  })

  it('keeps the last applied queued frame after a successful resync', async () => {
    vi.useFakeTimers()
    const app = await setup()
    let finish!: () => void
    vi.mocked(app.opts.reconcileConversationMemberships).mockReturnValueOnce(
      new Promise<void>(resolve => { finish = resolve }),
    )
    try {
      await act(async () => app.transport.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      await act(async () => {
        app.transport.replay('id: 125-0\nevent: update\ndata: {"type":"conversation.typing"}\n\n')
        app.transport.replay('id: 126-0\nevent: update\ndata: {"type":"conversation.typing"}\n\n')
      })
      await act(async () => finish())
      expect(app.transport.closed).toBe(false)
      await act(async () => { app.transport.onerror?.(); await vi.advanceTimersByTimeAsync(2000) })
      expect(TestEventSource.instances[1].url).toContain('after=126-0')
    } finally { await app.close(); vi.useRealTimers() }
  })

  it('stops queued updates after a resync replay requires reconnect', async () => {
    vi.useFakeTimers()
    const app = await setup()
    let finish!: () => void
    const updates = vi.fn()
    window.addEventListener('chatnet:realtime-update', updates)
    vi.mocked(app.opts.reconcileConversationMemberships).mockReturnValueOnce(
      new Promise<void>(resolve => { finish = resolve }),
    )
    try {
      await act(async () => app.transport.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      await act(async () => {
        app.transport.replay('id: 125-0\nevent: update\ndata: invalid-json\n\n')
        app.transport.replay('id: 126-0\nevent: update\ndata: {"type":"conversation.typing"}\n\n')
      })
      await act(async () => finish())
      expect(app.transport.closed).toBe(true)
      expect(updates).not.toHaveBeenCalled()
      await act(async () => vi.advanceTimersByTimeAsync(2000))
      expect(TestEventSource.instances[1].url).toContain('after=0-0')
    } finally {
      window.removeEventListener('chatnet:realtime-update', updates)
      await app.close()
      vi.useRealTimers()
    }
  })

  it('ignores resync frames from a closed connection before reconnect', async () => {
    vi.useFakeTimers()
    const app = await setup()
    try {
      await act(async () => app.transport.onerror?.())
      const refreshCount = vi.mocked(app.opts.refreshConversations).mock.calls.length
      await act(async () => app.transport.replay('id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n'))
      expect(app.opts.refreshConversations).toHaveBeenCalledTimes(refreshCount)
      await act(async () => vi.advanceTimersByTimeAsync(2000))
      expect(TestEventSource.instances[1].url).toContain('after=0-0')
    } finally { await app.close(); vi.useRealTimers() }
  })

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

  it('throttles session checks during repeated connection errors and resets on reopen', async () => {
    vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
    const now = vi.spyOn(Date, 'now').mockReturnValue(100_000)
    const app = await setup()
    try {
      await act(async () => app.transport.onopen?.())
      for (const time of [100_001, 110_000, 129_999]) {
        now.mockReturnValue(time)
        await act(async () => app.transport.onerror?.())
      }
      expect(app.opts.checkSession).not.toHaveBeenCalled()
      now.mockReturnValue(130_000)
      await act(async () => app.transport.onerror?.())
      expect(app.opts.checkSession).toHaveBeenCalledTimes(1)
      now.mockReturnValue(159_999)
      await act(async () => app.transport.onerror?.())
      expect(app.opts.checkSession).toHaveBeenCalledTimes(1)
      now.mockReturnValue(160_000)
      await act(async () => app.transport.onerror?.())
      expect(app.opts.checkSession).toHaveBeenCalledTimes(2)
      expect(app.events).toEqual([])
      now.mockReturnValue(170_000)
      await act(async () => app.transport.onopen?.())
      expect(app.events).toEqual(['A'])
      now.mockReturnValue(199_999)
      await act(async () => app.transport.onerror?.())
      expect(app.opts.checkSession).toHaveBeenCalledTimes(2)
      now.mockReturnValue(200_000)
      await act(async () => app.transport.onerror?.())
      expect(app.opts.checkSession).toHaveBeenCalledTimes(3)
      expect(TestEventSource.instances).toHaveLength(1)
    } finally { await app.close() }
  })

  it('removes reconnect-related listeners and refresh timers on cleanup', async () => {
    vi.useFakeTimers()
    vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
    const app = await setup()
    try {
      await act(async () => app.transport.onopen?.())
      await act(async () => window.dispatchEvent(new Event('online')))
      const counts = [
        vi.mocked(app.opts.reconcileConversationMemberships).mock.calls.length,
        vi.mocked(app.opts.refreshConversations).mock.calls.length,
        vi.mocked(app.opts.refreshCategoryConversations).mock.calls.length,
        vi.mocked(app.opts.checkSession).mock.calls.length,
      ]
      await app.close()
      await act(async () => {
        window.dispatchEvent(new Event('online'))
        document.dispatchEvent(new Event('visibilitychange'))
        app.transport.onerror?.()
        app.transport.onopen?.()
        await vi.advanceTimersByTimeAsync(180_000)
      })
      expect([
        vi.mocked(app.opts.reconcileConversationMemberships).mock.calls.length,
        vi.mocked(app.opts.refreshConversations).mock.calls.length,
        vi.mocked(app.opts.refreshCategoryConversations).mock.calls.length,
        vi.mocked(app.opts.checkSession).mock.calls.length,
      ]).toEqual(counts)
      expect(app.events).toEqual([])
      expect(app.transport.closed).toBe(true)
      expect(TestEventSource.instances).toHaveLength(1)
    } finally {
      if (!app.transport.closed) await app.close()
      vi.useRealTimers()
    }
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

describe('Phase 1 shared SSE wire fixtures (observed Web behavior)', () => {
  it.each(wireFixtures.cases)('$id', async (fixture) => {
    const app = await setup()
    const updateTypes: string[] = []
    const feed = () => updateTypes.push('feed.notification.updated')
    const activity = () => updateTypes.push('group.activity')
    window.addEventListener('chatnet:feed-notification-updated', feed)
    window.addEventListener('chatnet:group-activity', activity)
    try {
      await act(async () => {
        app.transport.onopen?.()
        app.transport.replay(fixture.wire)
      })
      expect(updateTypes).toEqual(fixture.observed.web.updateTypes)
      expect(app.opts.expireSession).toHaveBeenCalledTimes(fixture.observed.web.revoked)

      if (fixture.finish === 'disconnect' || fixture.id === 'eof') {
        // Model the browser's error/reopen callbacks; the hook does not own
        // the network retry or differentiate an EOF from a connection drop.
        await act(async () => app.transport.onerror?.())
        expect(app.events).toEqual([])
        await act(async () => app.transport.onopen?.())
        expect(app.events).toEqual(['A'])
        expect(app.opts.expireSession).not.toHaveBeenCalled()
      }
    } finally {
      window.removeEventListener('chatnet:feed-notification-updated', feed)
      window.removeEventListener('chatnet:group-activity', activity)
      await app.close()
    }
    expect(app.transport.closed).toBe(true)
  })
})
