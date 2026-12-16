// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, expect, it, vi } from 'vitest'
import FeedTopicRail from './FeedTopicRail'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const roots: Array<() => Promise<void>> = []
afterEach(async () => {
  for (const cleanup of roots.splice(0)) await cleanup()
  document.body.innerHTML = ''
  vi.clearAllMocks()
})

function mount(request: (path: string, init?: RequestInit) => Promise<Response>) {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  roots.push(async () => { await act(async () => root.unmount()) })
  return { host, render: async () => { await act(async () => root.render(<MemoryRouter><FeedTopicRail request={request} /></MemoryRouter>)) } }
}

it('links real trending topics to Discover and hides muted ones', async () => {
  const request = vi.fn(async () => Response.json([
    { key: 'da-nang', name: 'Đà Nẵng', postCount: 1200, authorCount: 3, preference: '' },
    { key: 'muted-topic', name: 'Chủ đề đã ẩn', postCount: 5, authorCount: 1, preference: 'mute' },
  ]))
  const view = mount(request)
  await view.render()
  expect(request).toHaveBeenCalledWith('/api/feed/topics?limit=8', expect.objectContaining({ cache: 'no-store' }))
  expect(view.host.textContent).toContain('Đà Nẵng')
  expect(view.host.textContent).not.toContain('Chủ đề đã ẩn')
  const links = [...view.host.querySelectorAll('a')].map(link => link.getAttribute('href'))
  expect(links).toEqual(['/discover?tab=topics', '/discover?tab=topics&topic=da-nang'])
  const strip = view.host.querySelector('ul')!
  expect(strip.classList.contains('flex-wrap')).toBe(true)
  expect(strip.classList.contains('overflow-x-auto')).toBe(false)
  expect(strip.classList.contains('p-0')).toBe(true)
  const chip = view.host.querySelector('ul a')!
  expect(chip.classList.contains('whitespace-nowrap')).toBe(true)
  expect(chip.querySelector('.wrap-anywhere')).toBeNull()
})

it('renders nothing without topics and stays retryable on failure', async () => {
  const empty = mount(vi.fn(async () => Response.json([])))
  await empty.render()
  expect(empty.host.querySelector('section')).toBeNull()
  const failed = mount(vi.fn(async () => ({ ok: false, status: 500 }) as Response))
  await failed.render()
  expect(failed.host.querySelector('[role="alert"]')).not.toBeNull()
  expect(failed.host.textContent).toContain('Không tải được chủ đề.')
})
