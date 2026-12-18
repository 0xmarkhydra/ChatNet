// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import SaveToCollectionDialog from './SaveToCollectionDialog'

const t = createUiTranslator('en')
const session = { token: 'mock', sessionId: 'collection-test', user: { id: 1, email: '', username: 'owner', displayName: 'Owner' } }
const board = { id: 'board', title: 'Vietnam travel', shared: false }
const list = '/api/feed/travel/passports/owner/collections'
const items = list + '/board/items'
const write = '/api/feed/travel/me/collections/board/items/'
let host: HTMLDivElement, root: Root
beforeEach(() => { vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true); host = document.createElement('div'); document.body.append(host); root = createRoot(host) })
afterEach(() => { act(() => root.unmount()); host.remove(); vi.unstubAllGlobals() })

const click = async (text: string) => {
  const button = Array.from(document.querySelectorAll('button')).find(b => b.textContent?.includes(text))
  expect(button, text).toBeDefined()
  await act(async () => button!.click())
}
const render = async (request: (path: string, init?: RequestInit) => Promise<Response>, ref = { placeId: null as string | null, postId: 42 as number | null }) => {
  const onClose = vi.fn(), onSaved = vi.fn()
  await act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef: { current: session } }}>
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <SaveToCollectionDialog request={request} reference={ref} title="Travel content" onClose={onClose} onSaved={onSaved}/>
    </UiLocaleContext.Provider>
  </SessionContext.Provider>))
  return { onClose, onSaved }
}
describe('direct collection saving', () => {
  it('adds an unsaved post without toggling its Feed bookmark', async () => {
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === list) return Response.json({ collections: [board], nextCursor: null })
      if (path === items) return Response.json({ items: [], nextCursor: null })
      if (path.startsWith(write) && init?.method === 'PUT') return new Response(null, { status: 204 })
      throw Error(path)
    })
    const view = await render(request)
    await click(board.title)
    const put = request.mock.calls.find(([,init]) => init?.method === 'PUT')!
    expect(put[0]).toMatch(/^\/api\/feed\/travel\/me\/collections\/board\/items\//)
    expect(JSON.parse(String(put[1]?.body))).toMatchObject({ placeId: null, postId: 42 })
    expect(request.mock.calls.some(([path]) => path.endsWith('/save'))).toBe(false)
    expect(view.onSaved).toHaveBeenCalledWith(t('profile.boardSavedOk'))
    expect(view.onClose).toHaveBeenCalledOnce()
  })
  it('checks paginated items and does not write a duplicate place', async () => {
    const request = vi.fn(async (path: string) => {
      if (path === list) return Response.json({ collections: [board], nextCursor: null })
      if (path === items) return Response.json({ items: [], nextCursor: 'next' })
      if (path === items + '?after=next') return Response.json({ items: [{ id: 'existing', placeId: 'wd-1', postId: null }], nextCursor: null })
      throw Error(path)
    })
    const view = await render(request, { placeId: 'wd-1', postId: null })
    const row = [...document.querySelectorAll('button')].find(b => b.textContent?.includes(board.title))!
    expect(row.disabled).toBe(true)
    expect(row.textContent).toContain(t('profile.boardAdded'))
    await click(board.title)
    expect(request).toHaveBeenCalledTimes(3)
    expect(view.onSaved).not.toHaveBeenCalled()
    expect(view.onClose).not.toHaveBeenCalled()
  })
  it('marks an existing post but lets the user choose another collection', async () => {
    const other = { id: 'other', title: 'Another board', shared: true }
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === list) return Response.json({ collections: [board, other], nextCursor: null })
      if (path === items) return Response.json({ items: [{ id: 'existing', placeId: null, postId: 42 }], nextCursor: null })
      if (path === list + '/other/items') return Response.json({ items: [], nextCursor: null })
      if (init?.method === 'PUT') return new Response(null, { status: 204 })
      throw Error(path)
    })
    const view = await render(request)
    const rows = [...document.querySelectorAll('button')]
    expect(rows.find(b => b.textContent?.includes(board.title))?.disabled).toBe(true)
    expect(rows.find(b => b.textContent?.includes(other.title))?.disabled).toBe(false)
    await click(other.title)
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT').map(([path]) => path)).toEqual([expect.stringContaining('/collections/other/items/')])
    expect(view.onSaved).toHaveBeenCalledWith(t('profile.boardSavedOk'))
  })
  it('reports a duplicate discovered after opening the picker without closing it', async () => {
    let reads = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === list) return Response.json({ collections: [board], nextCursor: null })
      if (path === items) return Response.json({ items: ++reads === 1 ? [] : [{ id: 'existing', placeId: null, postId: 42 }], nextCursor: null })
      throw Error(path)
    })
    const view = await render(request)
    await click(board.title)
    const row = [...document.querySelectorAll('button')].find(b => b.textContent?.includes(board.title))!
    expect(row.disabled).toBe(true)
    expect(document.querySelector('[role="status"]')?.textContent).toContain(t('profile.boardAdded'))
    expect(request.mock.calls.some(([, init]) => init?.method === 'PUT')).toBe(false)
    expect(view.onClose).not.toHaveBeenCalled()
    expect(view.onSaved).not.toHaveBeenCalled()
  })
  it('retries a failed write with the same item UUID and never confirms an unverified write', async () => {
    let fail = true
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === list) return Response.json({ collections: [board], nextCursor: null })
      if (path === items) return Response.json({ items: [], nextCursor: null })
      if (path.startsWith(write) && init?.method === 'PUT') {
        if (fail) { fail = false; return new Response(null, { status: 503 }) }
        return new Response(null, { status: 204 })
      }
      throw Error(path)
    })
    const view = await render(request)
    await click(board.title)
    expect(document.querySelector('[role="alert"]')).not.toBeNull()
    expect(view.onClose).not.toHaveBeenCalled()
    await click(board.title)
    const writes = request.mock.calls.filter(([,init]) => init?.method === 'PUT')
    expect(writes).toHaveLength(2)
    expect(writes[0][0]).toBe(writes[1][0])
    expect(view.onClose).toHaveBeenCalledOnce()
  })
  it('creates a private collection then adds the selected place', async () => {
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === list) return Response.json({ collections: [], nextCursor: null })
      if (path.startsWith(list + '/') && path.endsWith('/items')) return Response.json({ items: [], nextCursor: null })
      if (init?.method === 'PUT') return new Response(null, { status: 204 })
      throw Error(path)
    })
    const view = await render(request, { placeId: 'wd-1', postId: null })
    await click(t('profile.travelCreateCollection'))
    const input = document.querySelector<HTMLInputElement>('input[required]')!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, 'New board')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    await click(t('common.save'))
    const writes = request.mock.calls.filter(([,init]) => init?.method === 'PUT')
    expect(writes).toHaveLength(2)
    expect(JSON.parse(String(writes[0][1]?.body))).toMatchObject({ title: 'New board', shared: false })
    expect(writes[1][0]).toContain(writes[0][0] + '/items/')
    expect(JSON.parse(String(writes[1][1]?.body))).toMatchObject({ placeId: 'wd-1', postId: null })
    expect(view.onSaved).toHaveBeenCalledOnce()
  })
})
