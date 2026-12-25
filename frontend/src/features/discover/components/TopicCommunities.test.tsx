// @vitest-environment jsdom
import { MemoryRouter } from 'react-router-dom'
import { act, StrictMode } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import TopicCommunities from './TopicCommunities'
import { UiLocaleContext } from '@/shared/i18n/locale'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
let host: HTMLDivElement
let root: Root
const topic = (id: number) => ({ key: 'topic-' + id, name: 'Topic ' + id, postCount: 2, authorCount: 2 })
const response = (data: unknown) => ({ ok: true, json: async () => data }) as Response
function mount() {
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
}
async function render(request: (path: string) => Promise<Response>) {
  await act(async () => root.render(<StrictMode><UiLocaleContext.Provider value={{ locale: 'en' }}><main className="explore-page"><TopicCommunities request={request} /></main></UiLocaleContext.Provider></StrictMode>))
}
afterEach(() => { if (root) act(() => root.unmount()); host?.remove() })

it('fetches once even when parent recreates the request callback and result is empty', async () => {
  mount()
  const call = vi.fn(async (_path: string) => response({ items: [], hasMore: false, nextOffset: 0 }))
  await render(path => call(path))
  await render(path => call(path))
  await render(path => call(path))
  expect(call).toHaveBeenCalledTimes(1)
  expect(call.mock.calls[0][0]).toContain('limit=10&paged=1&offset=0')
  expect(host.textContent).toContain('No matching topic communities yet.')
  const scroll = host.querySelector('.explore-page')!
  scroll.scrollTop = 500
  await act(async () => scroll.dispatchEvent(new Event('scroll')))
  expect(call).toHaveBeenCalledTimes(1)
})

it('loads only one next page on scroll, stops at the end, and refreshes from offset zero', async () => {
  mount()
  const call = vi.fn(async (path: string) => response(path.includes('offset=10')
    ? { items: [topic(11), topic(12)], hasMore: false, nextOffset: 12 }
    : { items: Array.from({length: 10}, (_, i) => topic(i+1)), hasMore: true, nextOffset: 10 }))
  await render(path => call(path))
  expect(call).toHaveBeenCalledTimes(1)
  expect(host.querySelectorAll('.explore-community-card')).toHaveLength(10)
  const scroller = host.querySelector('.explore-page')!
  scroller.scrollTop = 300
  await act(async () => { scroller.dispatchEvent(new Event('scroll')); scroller.scrollTop = 310; scroller.dispatchEvent(new Event('scroll')) })
  expect(call).toHaveBeenCalledTimes(2)
  expect(call.mock.calls[1][0]).toContain('offset=10')
  expect(host.querySelectorAll('.explore-community-card')).toHaveLength(12)
  scroller.scrollTop = 500
  await act(async () => scroller.dispatchEvent(new Event('scroll')))
  expect(call).toHaveBeenCalledTimes(2)
  await act(async () => host.querySelector<HTMLButtonElement>('[aria-label="Refresh topics"]')!.click())
  expect(call).toHaveBeenCalledTimes(3)
  expect(call.mock.calls[2][0]).toContain('offset=0')
  expect(host.querySelectorAll('.explore-community-card')).toHaveLength(10)
})

it('does not retry a failed network request on rerender or scroll', async () => {
  mount()
  const call = vi.fn(async (_path: string) => ({ok:false}) as Response)
  await render(path => call(path))
  await render(path => call(path))
  const scroller = host.querySelector('.explore-page')!
  scroller.scrollTop = 500
  await act(async () => scroller.dispatchEvent(new Event('scroll')))
  expect(call).toHaveBeenCalledTimes(1)
})

it('replaces an alias in the URL with its canonical key', async () => {
  mount()
  const select = vi.fn()
  const request = async (path: string) => response(path.includes('exact=1') ? [topic(4)] : [])
  await act(async () => root.render(<MemoryRouter><UiLocaleContext.Provider value={{ locale: 'en' }}>
    <TopicCommunities request={request} initialTopic="old-name" onSelectTopic={select} />
  </UiLocaleContext.Provider></MemoryRouter>))
  expect(select).toHaveBeenCalledWith('topic-4', true)
  // ExplorePage remounts the detail using the canonical URL after replacement.
  await act(async () => root.render(<MemoryRouter><UiLocaleContext.Provider value={{ locale: 'en' }}>
    <TopicCommunities key="topic-4" request={request} initialTopic="topic-4" onSelectTopic={select} />
  </UiLocaleContext.Provider></MemoryRouter>))
  expect([...host.querySelectorAll('a')].map(link => link.getAttribute('href'))).toContain('/discover?tab=travel&topic=topic-4')
})

it('retries a failed next page at the same offset and deduplicates within a page', async () => {
  mount()
  let attempts = 0
  const request = vi.fn(async (path: string) => {
    if (path.includes('offset=0')) return response({ items: [topic(1)], hasMore: true, nextOffset: 1 })
    if (++attempts === 1) return { ok: false } as Response
    return response({ items: [topic(1), topic(2), topic(2)], hasMore: false, nextOffset: 4 })
  })
  await render(request)
  const action = () => host.querySelector<HTMLButtonElement>('section > button')!
  await act(async () => action().click())
  expect(host.querySelectorAll('.explore-community-card')).toHaveLength(1)
  await act(async () => action().click())
  expect(request.mock.calls[2][0]).toContain('offset=1')
  expect(host.querySelectorAll('.explore-community-card')).toHaveLength(2)
})
it('filters the topic catalogue by a real category and shows activity for the last week',async()=>{
  mount()
  const request=vi.fn(async(_path:string)=>response({items:[{...topic(1),recentCount:3}],hasMore:false}))
  await render(request)
  const food=[...host.querySelectorAll('button')].find(b=>b.textContent==='Food')!
  await act(async()=>food.click())
  expect(request.mock.calls.at(-1)?.[0]).toContain('category=food')
  expect(host.textContent).toContain('3 posts in 7 days')
})
