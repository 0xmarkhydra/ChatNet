// @vitest-environment jsdom
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it } from 'vitest'
import type { AppDataContext } from '../../../shared/types/api'
import type { FriendConnection } from '../types'
import { useContactData } from './useContactData'

describe('contact session isolation', () => {
  it('resets previous-account contacts during render and rejects stale setters after A → B → A', async () => {
    const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const context = {
      session: null,
      sessionRef: { current: null },
      apiFetch: async () => new Response('[]'),
      setStatus: () => {},
      setNotice: () => {},
    } as unknown as AppDataContext
    let oldSetter: ((value: FriendConnection[]) => void) | undefined
    let currentSetter: ((value: FriendConnection[]) => void) | undefined
    function Probe({ id }: { id: string }) {
      const data = useContactData({ ...context, session: { sessionId: id } as AppDataContext['session'] })
      useLayoutEffect(() => {
        currentSetter = data.setFriends
        if (id === 'a' && !oldSetter) oldSetter = data.setFriends
      })
      return <div>{data.friends.map(friend => friend.id).join(',')}</div>
    }

    try {
      await act(async () => root.render(<Probe id="a" />))
      await act(async () => currentSetter?.([{ id: 1 } as FriendConnection]))
      expect(host.textContent).toBe('1')
      await act(async () => root.render(<Probe id="b" />))
      expect(host.textContent).toBe('')
      await act(async () => currentSetter?.([{ id: 2 } as FriendConnection]))
      expect(host.textContent).toBe('2')
      await act(async () => root.render(<Probe id="a" />))
      expect(host.textContent).toBe('')
      await act(async () => oldSetter?.([{ id: 99 } as FriendConnection]))
      expect(host.textContent).toBe('')
    } finally {
      await act(async () => root.unmount())
      host.remove()
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })
})


it('projects saved contact metadata immutably and ignores stale visit callbacks', async () => {
  const previousAct = (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
  ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  const root = createRoot(document.createElement('div'))
  const context = {
    session: null, sessionRef: { current: null },
    apiFetch: async () => Response.json([]), setStatus: () => {}, setNotice: () => {},
  } as AppDataContext
  let state!: ReturnType<typeof useContactData>
  function Probe({ id }: { id: string }) {
    state = useContactData({ ...context, session: { sessionId: id } as AppDataContext['session'] })
    return null
  }
  const render = (id: string) => act(async () => root.render(<Probe id={id} />))
  const first = { nickname: 'Alice', note: '', favorite: false }
  const second = { nickname: 'Bob', note: 'Friend', favorite: true }
  try {
    await render('a')
    const stale = state.applySavedContactMetadata
    await act(async () => stale(1, first))
    const original = state.contactMetadata
    await act(async () => state.applySavedContactMetadata(2, second))
    expect(original).toEqual({ 1: first })
    expect(state.contactMetadata).toEqual({ 1: first, 2: second })
    await render('b')
    await render('a')
    await act(async () => stale(1, first))
    expect(state.contactMetadata).toEqual({})
    await act(async () => state.applySavedContactMetadata(2, second))
    expect(state.contactMetadata).toEqual({ 2: second })
  } finally {
    await act(async () => root.unmount())
    ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
  }
})
