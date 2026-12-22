// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { CollectionItem } from '../api/travelResources'
import TravelCollections from './TravelCollections'
import { Choices } from './TravelResources'

const collection = { id: 'collection-1', title: 'Hà Nội', shared: false }
const place = { id: 'hoan-kiem', name: 'Hoàn Kiếm', kind: 'poi', latitude: 21, longitude: 105 }
let root: Root
let host: HTMLDivElement
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  localStorage.clear()
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(() => {
  act(() => root.unmount())
  host.remove()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

function fixture(saved: (url: URL) => Response, places = (_url: URL) => Response.json([place])) {
  const items: CollectionItem[] = []
  return vi.fn<ProfileRequest>(async (path, init) => {
    const url = new URL(path, 'https://example.invalid')
    if (url.pathname === '/api/feed/places') return places(url)
    if (url.pathname === '/api/posts') return saved(url)
    if (init?.method === 'PUT') {
      items.push(JSON.parse(String(init.body)) as CollectionItem)
      return new Response(null, { status: 204 })
    }
    if (url.pathname.endsWith('/items')) return Response.json({ items, nextCursor: null })
    if (url.pathname.endsWith('/collections')) return Response.json({ collections: [collection], nextCursor: null })
    return new Response(null, { status: 404 })
  })
}

const t = createUiTranslator('en')
const dialog = () => document.querySelector<HTMLElement>('[role="dialog"]')!
function button(label: string, scope: HTMLElement = host) {
  const element = [...scope.querySelectorAll('button')].find(el => el.textContent?.includes(label))
  if (!element) throw Error('Missing button: ' + label)
  return element
}
const click = async (label: string, scope?: HTMLElement) => {
  await act(async () => button(label, scope).click())
}

async function mount(request: ProfileRequest, locale = 'en', readOnly = false) {
  await act(async () => root.render(
    <MemoryRouter><UiLocaleContext.Provider value={{ locale }}>
      <TravelCollections request={request} username="owner" readOnly={readOnly} />
    </UiLocaleContext.Provider></MemoryRouter>,
  ))
}
async function open(request: ProfileRequest) {
  await mount(request)
  await click(collection.title)
  await click(t('profile.boardAdd'))
}
async function search(input: HTMLInputElement, value: string) {
  vi.useFakeTimers()
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  await act(async () => { await vi.advanceTimersByTimeAsync(350) })
  vi.useRealTimers()
}
const submit = async () => {
  await act(async () => dialog().querySelector<HTMLButtonElement>('[data-slot="dialog-footer"] button:last-child')!.click())
}
const savedPage = Array.from({ length: 50 }, (_, index) => ({ id: 100 - index, content: 'Saved post ' + index }))

it('explains an empty bookmark list and saves a real place without a fabricated cover', async () => {
  const request = fixture(() => Response.json([]))
  await open(request)
  expect(dialog().textContent).toContain(t('profile.travelNoSavedPosts'))
  expect(dialog().querySelector('a[href="/feed?feed=saved"]')).toBeTruthy()
  expect(button(t('profile.boardAdd'), dialog()).disabled).toBe(true)
  await click(place.name, dialog())
  await submit()
  const write = request.mock.calls.find(([, init]) => init?.method === 'PUT')
  expect(JSON.parse(String(write?.[1]?.body))).toMatchObject({ placeId: place.id, postId: null })
  expect(host.querySelector('a[href*="place=hoan-kiem"]')).toBeTruthy()
  expect(host.querySelector('article img')).toBeNull()
})

it('paginates saved posts, retries the same cursor and keeps a selection across filters', async () => {
  let retry = false
  const request = fixture(url => {
    if (!url.searchParams.has('before')) return Response.json(savedPage)
    if (!retry) return new Response(null, { status: 503 })
    return Response.json([{ id: 2, content: 'Old saved post' }])
  })
  await open(request)
  await click(place.name, dialog())
  await click(t('profile.travelSavedPosts'), dialog())
  await click(t('profile.loadOlderPosts'), dialog())
  expect(dialog().querySelector('[role="alert"]')).toBeTruthy()
  retry = true
  await click(t('common.retry'), dialog())
  expect(request.mock.calls.filter(([url]) => url.includes('before=51') && url.includes('scope=saved'))).toHaveLength(2)
  await click('Old saved post', dialog())
  await submit()
  const writes = request.mock.calls.filter(([, init]) => init?.method === 'PUT').map(([,init]) => JSON.parse(String(init?.body)))
  expect(writes).toMatchObject([{ placeId: place.id, postId: null }, { placeId: null, postId: 2 }])
  expect(host.querySelector('a[href*="/posts/2"]')).toBeTruthy()
})

it('keeps places usable on a post failure and searches only saved posts on the server after retry', async () => {
  let fails = true
  const request = fixture(url => fails ? new Response(null, { status: 503 }) :
    Response.json(url.searchParams.has('q') ? [{ id: 9, content: '', authorDisplayName: 'Kyoto photos', attachments: [{ kind: 'image', url: '/kyoto.jpg' }] }] : []))
  await open(request)
  expect(button(place.name, dialog()).disabled).toBe(false)
  expect(dialog().textContent).not.toContain(t('profile.travelNoSavedPosts'))
  fails = false
  await click(t('common.retry'), dialog())
  await click(t('profile.travelSavedPosts'), dialog())
  const calls = request.mock.calls.length
  await search(dialog().querySelector('input')!, 'Kyoto')
  const urls = request.mock.calls.slice(calls).map(([path]) => path)
  expect(urls).toHaveLength(1)
  expect(urls[0]).toContain('scope=saved')
  expect(urls[0]).toContain('q=Kyoto')
  expect(dialog().textContent).toContain('Kyoto photos')
  const image = dialog().querySelector('img')!
  expect(image.getAttribute('src')).toBe('/kyoto.jpg')
  await act(async () => { image.dispatchEvent(new Event('error')) })
  expect(dialog().querySelector('img')).toBeNull()
})

it('never requests personal bookmarks or exposes private boards to visitors', async () => {
  const request = fixture(() => Response.json(savedPage))
  await mount(request, 'en', true)
  expect(host.textContent).not.toContain(collection.title)
  expect(host.textContent).not.toContain(t('profile.travelCreateCollection'))
  expect(request.mock.calls.every(([url]) => url.endsWith('/collections'))).toBe(true)
})

it('localizes saved-post guidance and the picker search in all five languages', async () => {
  const request = fixture(() => Response.json([]))
  await open(request)
  await click(t('profile.travelSavedPosts'), dialog())
  for (const locale of ['vi', 'en', 'zh', 'ja', 'ko']) {
    await mount(request, locale)
    const translate = createUiTranslator(locale)
    expect(dialog().textContent).toContain(translate('profile.travelNoSavedPosts'))
    expect(dialog().querySelector('input')?.getAttribute('aria-label')).toBe(translate('profile.travelSearchSavedPost'))
  }
})

it('searches places independently and never fetches saved posts for place-only recaps', async () => {
  const request = fixture(() => Response.json(savedPage), url => Response.json(url.searchParams.get('q') === 'Hồ & Núi' ? [place] : []))
  await act(async () => root.render(<MemoryRouter>
    <Choices request={request} value={{ placeId: null, postId: null }} disabled={false} onChange={vi.fn()} placesOnly />
  </MemoryRouter>))
  await search(host.querySelector('input')!, 'Hồ & Núi')
  expect(host.querySelector('select')?.textContent).toContain(place.name)
  expect(request.mock.calls.every(([url]) => url.startsWith('/api/feed/places'))).toBe(true)
})

it('continues a batch after an existing item on a later page returns a duplicate conflict', async () => {
  const base = fixture(() => Response.json([{ id: 92, content: 'A bookmarked walk' }]))
  const request = vi.fn<ProfileRequest>(async (path, init) => {
    if (init?.method === 'PUT' && JSON.parse(String(init.body)).placeId === place.id) {
      return new Response(null, { status: 409 })
    }
    return base(path, init)
  })
  await open(request)
  await click(place.name, dialog())
  await click('A bookmarked walk', dialog())
  await submit()
  expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(2)
  expect(dialog()).toBeNull()
  expect(host.querySelector('a[href*="/posts/92"]')).toBeTruthy()
})

it('ignores late search results and keeps the saved-only scope in the quick picker', async () => {
  let finish: (response: Response) => void = () => {}
  const delayed = new Promise<Response>(resolve => { finish = resolve })
  const base = fixture(url => Response.json(url.searchParams.get('q') === 'second'
    ? [{ id: 3, content: 'Updated result' }] : savedPage))
  const request = vi.fn<ProfileRequest>(async (path, init) =>
    path.includes('q=first') && path.startsWith('/api/posts?') ? delayed : base(path, init))
  await mount(request)
  await click(t('profile.travelViewAll'))
  const input = dialog().querySelector('input')!
  await search(input, 'first')
  await search(input, 'second')
  await act(async () => finish(Response.json([{ id: 4, content: 'Stale result' }])))
  expect(dialog().textContent).toContain('Updated result')
  expect(dialog().textContent).not.toContain('Stale result')
  const places = request.mock.calls.filter(([path]) => path.startsWith('/api/feed/places'))
  expect(places.length).toBeGreaterThan(0)
  expect(places.every(([path]) => path.includes('saved=1'))).toBe(true)
  expect(dialog().textContent).not.toContain(place.name)
})
