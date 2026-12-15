// @vitest-environment jsdom
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import type { Session } from '../../../shared/types/session'
import { usePrivacySettings } from './usePrivacySettings'

type UserPrivacy = NonNullable<ReturnType<typeof usePrivacySettings>['privacy']>

describe('privacy session isolation', () => {
  it('hides the previous account immediately and rejects its late response and setter', async () => {
    const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const pending: Array<(response: Response) => void> = []
    const apiFetch = () => new Promise<Response>(resolve => { pending.push(resolve) })
    const settings = { searchableByUsername: true, searchableByName: true, searchableByEmail: false, allowFriendRequests: true, showOnlineStatus: false } as UserPrivacy
    let oldSetter: ((value: UserPrivacy | null) => void) | undefined
    function Probe({ id }: { id: string }) {
      const state = usePrivacySettings({ apiFetch, session: { sessionId: id, token: id } as Session })
      useLayoutEffect(() => { if (id === 'a') oldSetter = state.setPrivacy })
      return <div>{state.privacy ? 'loaded' : 'empty'}</div>
    }

    try {
      await act(async () => root.render(<Probe id="a" />))
      await act(async () => pending[0](new Response(JSON.stringify(settings))))
      expect(host.textContent).toBe('loaded')
      await act(async () => root.render(<Probe id="b" />))
      expect(host.textContent).toBe('empty')
      await act(async () => oldSetter?.(settings))
      expect(host.textContent).toBe('empty')
      await act(async () => pending[1](new Response(JSON.stringify({ ...settings, showOnlineStatus: true }))))
      expect(host.textContent).toBe('loaded')
    } finally {
      await act(async () => root.unmount())
      host.remove()
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })

  it('ignores an earlier save after A → B → A and starts one save per visit', async () => {
    const previousAct = (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    const root = createRoot(host)
    const initial: UserPrivacy = {
      searchableByUsername: true, searchableByName: true, searchableByEmail: false,
      allowFriendRequests: true, showOnlineStatus: true,
    }
    const changed = { ...initial, showOnlineStatus: false }
    let resolveSave!: (response: Response) => void
    const pending = new Promise<Response>(resolve => { resolveSave = resolve })
    const apiFetch = vi.fn((_: string, init?: RequestInit) =>
      init?.method === 'PUT' ? pending : Promise.resolve(Response.json(initial)))
    const setNotice = vi.fn()
    let state!: ReturnType<typeof usePrivacySettings>
    function Probe({ id }: { id: string }) {
      const session = { sessionId: id, token: 'token-' + id } as Session
      state = usePrivacySettings({ apiFetch, session, setNotice })
      return null
    }
    const render = (id: string) => act(async () => root.render(<Probe id={id} />))
    try {
      await render('a')
      await act(async () => {
        void state.savePrivacy(changed)
        void state.savePrivacy(changed)
      })
      expect(apiFetch.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
      await render('b')
      await render('a')
      await act(async () => resolveSave(Response.json(changed)))
      expect(state.privacy).toEqual(initial)
      expect(setNotice).not.toHaveBeenCalled()
    } finally {
      await act(async () => root.unmount())
      ;(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    }
  })
})