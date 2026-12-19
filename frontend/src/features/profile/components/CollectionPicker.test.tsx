// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import CollectionPicker from './CollectionPicker'
import type { Choice } from '../hooks/useCollectionChoices'

it('keeps confirmed items disabled and retries only the unsaved selection', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const store = new Map<string, string>()
  vi.stubGlobal('localStorage', { getItem: (key: string) => store.get(key) ?? null, setItem: (key: string, value: string) => store.set(key, value), removeItem: (key: string) => store.delete(key) })
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const board = { id: 'picker-regression', title: 'Vietnam travel', shared: false }
  const items: Choice[] = [
    { id: 'place:first', placeId: 'first', postId: null, title: 'First place', subtitle: '', saved: true },
    { id: 'post:42', placeId: null, postId: 42, title: 'Second post', subtitle: '', saved: true },
  ]
  const source = { items, loading: false, error: false, offline: false, cursor: null, reload: vi.fn(), more: vi.fn(async () => {}) }
  const choices = { posts: { ...source, items: items.slice(1) }, places: { ...source, items: [] } }
  const writes = vi.fn(async (_path: string) => new Response(null, { status: 204 }))
  writes.mockResolvedValueOnce(new Response(null, { status: 204 }))
  writes.mockResolvedValueOnce(new Response(null, { status: 503 }))
  const request = async (path: string, init?: RequestInit) => init?.method === 'PUT' ? writes(path) :
    Response.json([{ id: 'first', name: 'First place', saved: true, kind: 'poi', latitude: 1, longitude: 2 }])
  const done = vi.fn()
  const t = createUiTranslator('en')
  const click = async (button: HTMLButtonElement) => { await act(async () => button.click()) }
  const rows = () => Array.from(document.querySelectorAll<HTMLButtonElement>('[role="dialog"] button[aria-pressed]')).filter(b => b.textContent?.includes('First place') || b.textContent?.includes('Second post'))
  const submit = () => Array.from(document.querySelectorAll<HTMLButtonElement>('[role="dialog"] [data-slot="dialog-footer"] button')).at(-1)!
  try {
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>
      <CollectionPicker request={request} username="picker-regression" board={board} existing={[]} choices={choices} close={() => {}} done={done}/>
    </UiLocaleContext.Provider>))
    expect(rows()).toHaveLength(2)
    await click(rows()[0])
    await click(rows()[1])
    await click(submit())
    expect(writes).toHaveBeenCalledTimes(2)
    expect(rows()[0].disabled).toBe(true)
    expect(rows()[0].textContent).toContain(t('profile.boardAdded'))
    expect(rows()[1].getAttribute('aria-pressed')).toBe('true')
    expect(document.querySelector('[role="alert"]')?.textContent).toContain(t('profile.boardPartial'))
    expect(done).not.toHaveBeenCalled()
    const retryPath = writes.mock.calls[1][0]
    await click(submit())
    expect(writes).toHaveBeenCalledTimes(3)
    expect(writes.mock.calls[2][0]).toBe(retryPath)
    expect(done).toHaveBeenCalledOnce()
  } finally {
    await act(async () => root.unmount())
    host.remove()
    localStorage.removeItem('sovo:travel:draft:v1:collection-selection:picker-regression:picker-regression')
    localStorage.removeItem('sovo:travel:draft:v1:item:picker-regression:picker-regression')
    vi.unstubAllGlobals()
  }
})
