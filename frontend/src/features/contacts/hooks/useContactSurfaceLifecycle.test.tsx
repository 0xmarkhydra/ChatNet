// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it } from 'vitest'
import type { Session } from '../../../shared/types/session'
import type { Tab } from '../../../shared/types/navigation'
import { useBlockedUsers } from './useBlockedUsers'
import { useContactData, useContactSurfaceLifecycle } from './useContactData'
import { useFriendSearch } from './useFriendSearch'

it('owns contact refresh and suggestion cancellation across route transitions', async () => {
  const previousAct = (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
  ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const session = { sessionId: 'A', token: 'token' } as Session
  const sessionRef = { current: session }
  const calls: string[] = []
  let suggestionSignal: AbortSignal | null | undefined
  let finishSuggestion!: (value: Response) => void
  const apiFetch = (path: string, init?: RequestInit): Promise<Response> => {
    calls.push(path)
    if (path === '/api/users/suggestions') {
      suggestionSignal = init?.signal
      return new Promise(resolve => { finishSuggestion = resolve })
    }
    return Promise.resolve(Response.json(path === '/api/v1/entities/friends' ? [{ id: 1, username: 'friend' }] : []))
  }
  function Probe({ tab, mode }: { tab: Tab; mode: string }) {
    const data = useContactData({ session, sessionRef, apiFetch, setStatus: () => {}, setNotice: () => {} })
    const blocked = useBlockedUsers({ sessionId: session.sessionId })
    const search = useFriendSearch({})
    useContactSurfaceLifecycle({
      token: session.token, sessionId: session.sessionId, apiFetch,
      tab, desktopSection: null, newChatMode: mode, data, blocked, search,
    })
    return <span>{data.friends.length}|{search.friendResults.length}|{search.friendSearching ? 'busy' : 'idle'}</span>
  }
  try {
    await act(async () => root.render(<Probe tab="feed" mode="none" />))
    expect(calls).toEqual([])
    await act(async () => root.render(<Probe tab="contacts" mode="none" />))
    expect([...calls].sort()).toEqual(['/api/contacts', '/api/users/suggestions', '/api/v1/entities/friends', '/api/v1/entities/friends/requests'])
    expect(host.textContent).toBe('1|0|busy')
    await act(async () => root.render(<Probe tab="chat" mode="group" />))
    expect(suggestionSignal?.aborted).toBe(true)
    expect(calls.filter(path => path === '/api/v1/entities/friends')).toHaveLength(2)
    expect(calls.filter(path => path === '/api/users/suggestions')).toHaveLength(1)
    await act(async () => finishSuggestion(Response.json([{ id: 2, username: 'stale' }])))
    expect(host.textContent).toBe('1|0|idle')
  } finally {
    await act(async () => root.unmount())
    host.remove()
    ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
  }
})
