// @vitest-environment jsdom
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import type { Session } from '../lib/session'
import { useAccountSessions } from './useAccountSessions'

describe('account session request ordering', () => {
  it('blocks a second revoke request before React renders the busy state', async () => {
    const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const originalConfirm = window.confirm
    window.confirm = vi.fn(() => true)
    const fetchMock = vi.fn(() => new Promise<Response>(resolve => {
      resolveFetch = resolve
    }))
    const originalFetch = globalThis.fetch
    globalThis.fetch = fetchMock as typeof fetch
    let resolveFetch: ((response: Response) => void) | undefined
    const sessionRef = { current: { sessionId: 'A', refreshToken: 'test' } as Session }
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const noop = vi.fn()
    let revoke: (() => Promise<void>) | undefined

    function Probe() {
      const actions = useAccountSessions({
        logout: noop, session: sessionRef.current, sessionRef, setNotice: noop,
      })
      useLayoutEffect(() => { revoke = () => actions.revokeAccountSessions() })
      return null
    }

    try {
      await act(async () => root.render(<Probe />))
      let first: Promise<void> | undefined
      await act(async () => {
        first = revoke?.()
        await revoke?.()
      })
      expect(fetchMock).toHaveBeenCalledTimes(1)
      await act(async () => { resolveFetch?.(new Response('{}')); await first })
      await act(async () => { void revoke?.() })
      expect(fetchMock).toHaveBeenCalledTimes(2)
      await act(async () => resolveFetch?.(new Response('{}')))
    } finally {
      await act(async () => root.unmount())
      host.remove()
      globalThis.fetch = originalFetch
      window.confirm = originalConfirm
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })
})

it('ignores an old device-list response and preserves a new visit lock after A-B-A', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const a = { sessionId: 'A', refreshToken: 'test' } as Session
  const b = { sessionId: 'B', refreshToken: 'test' } as Session
  const sessionRef = { current: a }
  const pending: Array<(response: Response) => void> = []
  const fetchMock = vi.fn(() => new Promise<Response>(resolve => pending.push(resolve)))
  vi.stubGlobal('fetch', fetchMock)
  const root = createRoot(document.createElement('div'))
  const noop = vi.fn()
  let state!: ReturnType<typeof useAccountSessions>
  function Probe({ session }: { session: Session }) {
    state = useAccountSessions({ logout: noop, session, sessionRef, setNotice: noop })
    return null
  }
  async function render(session: Session) {
    sessionRef.current = session
    await act(async () => root.render(<Probe session={session} />))
  }
  try {
    await render(a)
    let old!: Promise<void>
    await act(async () => { old = state.fetchAccountSessions() })
    expect(state.sessionsBusy).toBe(true)
    await render(b)
    expect(state.sessionsBusy).toBe(false)
    await render(a)
    let current!: Promise<void>
    await act(async () => { current = state.fetchAccountSessions() })
    expect(fetchMock).toHaveBeenCalledTimes(2)
    await act(async () => { pending[0](Response.json([{ id: 'old' }])); await old })
    expect(state.sessionsBusy).toBe(true)
    expect(state.sessionsOpen).toBe(false)
    expect(state.managedSessions).toEqual([])
    await act(async () => { await state.fetchAccountSessions() })
    expect(fetchMock).toHaveBeenCalledTimes(2)
    await act(async () => { pending[1](Response.json([{ id: 'new' }])); await current })
    expect(state.sessionsBusy).toBe(false)
    expect(state.sessionsOpen).toBe(true)
    expect(state.managedSessions).toEqual([{ id: 'new' }])
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
