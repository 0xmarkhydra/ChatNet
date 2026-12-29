// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { TripInvitations } from './TripInvitations'

it('names the inviter, separates shared trips and accepts an invitation', async () => {
  Reflect.set(globalThis, 'IS_REACT_ACT_ENVIRONMENT', true)
  const request = vi.fn(async (path: string, init?: RequestInit) => {
    if (init?.method && init.method !== 'GET') return new Response(null, { status: 204 })
    if (path.startsWith('/api/users/')) return Response.json({ id: 1, displayName: 'Linh' })
    return Response.json([
      { id: 'a', owner: 'user_1', title: 'Hà Nam', accepted: false },
      { id: 'b', owner: 'user_1', title: 'Huế', accepted: true },
    ])
  })
  const host = document.body.appendChild(document.createElement('div'))
  const root = createRoot(host)
  await act(async () => root.render(<TripInvitations request={request} pendingOnly />))
  await vi.waitFor(() => expect(host.textContent).toContain('Lời mời chuyến đi1'))
  expect(document.body.textContent).not.toContain('Linh mời bạn đi cùng')
  await act(async () => host.querySelector('button')!.click())
  expect(document.body.textContent).toContain('Linh mời bạn đi cùng')
  expect(document.body.textContent).not.toContain('Huế')
  expect(request.mock.calls.filter(([path]) => path.startsWith('/api/users/'))).toHaveLength(1)
  await act(async () => [...document.querySelectorAll('button')].find(button => button.textContent === 'Chấp nhận')!.click())
  expect(request.mock.calls.some(([path, init]) => init?.method === 'PUT' && path.endsWith('/invitations/user_1/a'))).toBe(true)
  await act(async () => root.unmount())
  host.remove()
})
