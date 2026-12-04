// @vitest-environment jsdom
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
