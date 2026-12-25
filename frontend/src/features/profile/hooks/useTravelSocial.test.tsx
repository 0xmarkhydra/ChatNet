// @vitest-environment jsdom
import { act, useEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, afterEach, beforeEach, expect, it, vi } from 'vitest'
import type { ProfileRequest } from '../api/profile'
import { useTravelSocial } from './useTravelSocial'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const body = (join: string) => ({ joinRequests: [], join, poll: null, companions: [] })
let current: ReturnType<typeof useTravelSocial>
function Harness({ request, username, sessionKey }: { request: ProfileRequest; username: string | null; sessionKey: string }) {
  const state = useTravelSocial({ request, username, sessionKey, friends: username === null ? 'a,b' : '' })
  useEffect(() => { current = state })
  return null
}
let host: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => { host = document.createElement('div'); root = createRoot(host) })
afterEach(() => act(() => root.unmount()))
const render = (request: ProfileRequest, username: string | null, sessionKey = 's') => act(async () => root.render(<Harness request={request} username={username} sessionKey={sessionKey} />))

it('reads the owner and visitor documents from the session API', async () => {
  const request = vi.fn(async (path: string) => { void path; return Response.json(body('sent')) })
  await render(request, null)
  expect(request.mock.calls[0][0]).toBe('/api/feed/travel/me/social?friends=a%2Cb')
  await render(request, 'nam')
  expect(request.mock.lastCall![0]).toBe('/api/feed/travel/passports/nam/social')
  expect(current.data?.join).toBe('sent')
})

it('hides the feature on 404 and offers a retry on other failures', async () => {
  await render(async () => new Response(null, { status: 404 }), 'nam')
  expect(current).toMatchObject({ data: null, loadFailed: false })
  let status = 503
  await render(async () => status === 200 ? Response.json(body('none')) : new Response(null, { status }), 'lan')
  expect(current.loadFailed).toBe(true)
  status = 200
  await act(async () => current.retry())
  expect(current).toMatchObject({ loadFailed: false, data: { join: 'none' } })
})

it('reloads the server state after a rejected write', async () => {
  let join = 'none'
  await render(async (_path, init) => init?.method === 'PUT' ? (join = 'accepted', new Response(null, { status: 409 })) : Response.json(body(join)), 'nam')
  await act(async () => { expect(await current.change({ path: '/join', body: { tripId: 't', sent: true } })).toBe(false) })
  expect(current).toMatchObject({ busy: false, failed: '/join', data: { join: 'accepted' } })
})

it('keeps data read for a new scope while an old write is still finishing', async () => {
  const pending: ((response: Response) => void)[] = []
  const request: ProfileRequest = (_path, init) => init?.method === 'PUT' || pending.length === 1
    ? new Promise(resolve => pending.push(resolve)) : Promise.resolve(Response.json(body('none')))
  await render(request, 'nam', 'friend')
  let write: Promise<boolean>
  await act(async () => { write = current.change({ path: '/join', body: { tripId: 't', sent: true } }) })
  await render(request, 'nam', 'stranger')
  await act(async () => { pending[0](Response.json(body('sent'))); await write })
  await act(async () => pending[1](Response.json(body('accepted'))))
  expect(current.data?.join).toBe('accepted')
})
