// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import type { Session } from '@/shared/types/session'
import { createPrivateTravelJournal } from '../lib/travelPrivateRecovery'
import { useTravelPrivate, type TravelPrivateState } from './useTravelPrivate'

const session = (id: number): Session => ({ sessionId: 'session-' + id, token: 'fixture', user: { id, username: 'user' + id, displayName: 'Fixture', email: '' } })
const id = '65089e8a-3990-47b4-a044-6683992ec722'
const note = { id, content: 'Hà Nội', createdAt: '2026-01-01T00:00:00Z', updatedAt: '2026-01-01T00:00:00Z' }

it('keeps uncertain writes durable, checks the server without resending, and isolates accounts', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const records = new Map<string, string>()
  const storage = { getItem: (key: string) => records.get(key) ?? null, setItem: (key: string, value: string) => { records.set(key, value) }, removeItem: (key: string) => { records.delete(key) } }
  vi.stubGlobal('localStorage', storage)
  const descriptor = Object.getOwnPropertyDescriptor(navigator, 'locks')
  Object.defineProperty(navigator, 'locks', { configurable: true, value: { request: async (_: string, _options: unknown, cb: (lock: object) => Promise<unknown>) => cb({}) } })
  const root = createRoot(document.createElement('div'))
  const sessionRef: { current: Session | null } = { current: null }
  let state: TravelPrivateState
  let committed = false
  let remoteNote = note
  let rejectStale = false
  const intent = { kind: 'note', id, content: note.content, version: 'new' } as const
  const request = vi.fn(async (path: string, init?: RequestInit) => {
    const owner = sessionRef.current?.user.id === 1
    if (init?.method === 'PUT') {
      expect(owner).toBe(true)
      if (rejectStale) {
        expect(path).toContain('?version=' + encodeURIComponent(note.updatedAt))
        return new Response(null, { status: 409 })
      }
      expect(path).toBe('/api/feed/travel/me/notes/' + id + '?version=new')
      expect(createPrivateTravelJournal(storage, 1).read()).toEqual(intent)
      committed = true
      throw new TypeError('Lost response')
    }
    if (path.includes('/notes?')) return Response.json({ notes: owner && committed ? [remoteNote] : [], nextCursor: null })
    if (path.endsWith('/notes/' + id)) return owner && committed ? Response.json(remoteNote) : new Response(null, { status: 404 })
    return Response.json({ codes: [] })
  })
  function View({ value }: { value: Session }) {
    state = useTravelPrivate(request, value.user.username, value.sessionId)
    return null
  }
  async function render(account: number) {
    const value = session(account)
    sessionRef.current = value
    await act(async () => root.render(<SessionContext.Provider value={{ session: value, sessionRef }}><View key={value.sessionId} value={value}/></SessionContext.Provider>))
  }
  try {
    await render(1)
    expect(state!.writable).toBe(true)
    await act(async () => { expect(await state!.mutate(intent)).toBe(false) })
    expect(state!.pending).toEqual(intent)
    expect(createPrivateTravelJournal(storage, 1).read()).toEqual(intent)
    await render(2)
    expect(state!.pending).toBeNull()
    expect(state!.notes).toEqual([])
    await render(1)
    expect(state!.pending).toEqual(intent)
    await act(async () => { expect(await state!.verify()).toBe(true) })
    expect(state!.pending).toBeNull()
    expect(state!.notes).toEqual([note])
    expect(createPrivateTravelJournal(storage, 1).read()).toBeNull()
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
    remoteNote = { ...note, content: 'Updated remotely', updatedAt: '2026-01-01T00:00:01Z' }
    rejectStale = true
    await act(async () => { expect(await state!.mutate({ ...intent, content: 'Local stale draft', version: note.updatedAt })).toBe(false) })
    expect(state!.conflict).toBe(true)
    expect(state!.writable).toBe(false)
    expect(state!.pending).toBeNull()
    expect(state!.notes).toEqual([note])
    expect(createPrivateTravelJournal(storage, 1).read()).toBeNull()
    await act(async () => state!.retry())
    expect(state!.conflict).toBe(false)
    expect(state!.notes).toEqual([remoteNote])
    expect(state!.writable).toBe(true)
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(2)
  } finally {
    await act(async () => root.unmount())
    if (descriptor) Object.defineProperty(navigator, 'locks', descriptor)
    else Reflect.deleteProperty(navigator, 'locks')
    vi.unstubAllGlobals()
  }
})
