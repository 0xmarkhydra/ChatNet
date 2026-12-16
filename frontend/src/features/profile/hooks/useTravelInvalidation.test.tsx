// @vitest-environment jsdom
import { act, createElement } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import type { Session } from '@/shared/types/session'
import { useTravelInvalidation } from './useTravelInvalidation'

it('coalesces invalidations, defers refresh while blocked, and ignores old sessions', async () => {
  const globals = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
  const previous = globals.IS_REACT_ACT_ENVIRONMENT
  globals.IS_REACT_ACT_ENVIRONMENT = true
  vi.useFakeTimers()
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  const host = document.createElement('div')
  const root = createRoot(host)
  const refresh = vi.fn()
  const session: Session = {
    token: 'token', sessionId: 'A',
    user: { id: 1, email: 'a@test.invalid', username: 'A', displayName: 'A' },
  }
  const sessionRef = { current: session }
  function Probe({ blocked }: { blocked: boolean }) {
    useTravelInvalidation(true, blocked, ['journal'], refresh)
    return null
  }
  const render = (blocked: boolean) => act(async () => {
    root.render(createElement(SessionContext.Provider, { value: { session, sessionRef } }, createElement(Probe, { blocked })))
  })
  const update = (sessionId: string, scope: string) => window.dispatchEvent(new CustomEvent('chatnet:travel-updated', { detail: { sessionId, scope } }))
  const tick = () => act(async () => { vi.advanceTimersByTime(500) })
  try {
    await render(true)
    update('A', 'journal')
    update('A', 'journal')
    await tick()
    expect(refresh).not.toHaveBeenCalled()
    await render(false)
    await tick()
    expect(refresh).toHaveBeenCalledTimes(1)
    update('B', 'journal')
    update('A', 'wishes')
    await tick()
    expect(refresh).toHaveBeenCalledTimes(1)
    update('A', 'journal')
    update('A', 'journal')
    await tick()
    expect(refresh).toHaveBeenCalledTimes(2)
    window.dispatchEvent(new CustomEvent('chatnet:sse-reconnected', { detail: { sessionId: 'A' } }))
    await tick()
    expect(refresh).toHaveBeenCalledTimes(3)
    sessionRef.current = { ...session, sessionId: 'B' }
    update('A', 'journal')
    await tick()
    expect(refresh).toHaveBeenCalledTimes(3)
  } finally {
    await act(async () => root.unmount())
    vi.restoreAllMocks()
    vi.useRealTimers()
    globals.IS_REACT_ACT_ENVIRONMENT = previous
  }
})
