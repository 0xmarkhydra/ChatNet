// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router-dom'
import StoryHighlights from './StoryHighlights'

it('shows an expired highlight on the profile and lets only its author remove it', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const item = {
    id: 12, title: 'Chuyến đi', author: 'owner', text: 'Tin đã hết hạn',
    background: 'indigo', createdAt: '2026-11-12T00:00:00Z', expiresAt: '2026-11-13T00:00:00Z',
  }
  const next = { ...item, id: 13, title: 'Kỷ niệm', text: 'Tin nổi bật tiếp theo' }
  let removed = false
  const request = vi.fn(async (_url: string, init?: RequestInit) => {
    if (init?.method === 'DELETE') {
      removed = true
      return new Response(null, { status: 204 })
    }
    return Response.json(removed ? [next] : [item, next])
  })
  async function click(text: string) {
    const target = [...document.querySelectorAll('button')].find(button => button.textContent?.includes(text))
    if (!target) throw new Error('Button missing: ' + text)
    await act(async () => target.click())
  }
  try {
    await act(async () => root.render(<MemoryRouter initialEntries={['/users/owner']}><StoryHighlights key="visitor" username="owner" request={request} /></MemoryRouter>))
    const tile = host.querySelector<HTMLButtonElement>('ul[role="list"] button[aria-label="Chuyến đi"]')
    expect(tile?.textContent).toContain('Tin đã hết hạn')
    await act(async () => tile?.click())
    const viewer = document.querySelector('[role="dialog"][data-slot="story-viewer"]')
    expect(viewer?.querySelector('[data-slot="story-media"]')?.textContent).toContain('Tin đã hết hạn')
    expect(viewer?.textContent).not.toContain('Khả dụng trong 24 giờ')
    expect(host.textContent).not.toContain('Chỉnh sửa tin nổi bật')
    expect(request).toHaveBeenCalledTimes(1)
    const forward = viewer?.querySelector<HTMLButtonElement>('button[aria-label="Story tiếp theo"]')
    expect(forward).not.toBeNull()
    await act(async () => forward?.click())
    expect(viewer?.querySelector('[data-slot="story-media"]')?.textContent).toContain(next.text)
    expect(viewer?.querySelector('[aria-label="Tin 2 trên 2"]')).not.toBeNull()
    await click('Đóng')
    expect(document.querySelector('[data-slot="story-viewer"]')).toBeNull()
    await act(async () => root.render(<MemoryRouter><StoryHighlights key="owner" username="owner" request={request} owner mobileProfile /></MemoryRouter>))
    const open = host.querySelector<HTMLButtonElement>('button[aria-label="Chuyến đi"]')
    expect(open?.querySelector('[data-story-background]')?.className).toContain('aspect-[9/16]')
    expect(open?.className).toContain('rounded-xl')
    expect(host.querySelector('button[aria-label^="Quản lý Tin nổi bật"]')).toBeNull()
    await act(async () => open?.click())
    expect(document.querySelector('[data-slot="story-viewer"]')?.textContent).not.toContain('Đổi tên')
    await click('Đóng')
    await click('Chỉnh sửa tin nổi bật')
    const manage = [...document.querySelectorAll<HTMLButtonElement>('[role="dialog"] button')].find(button => button.textContent === 'Chuyến đi')
    expect(manage).toBeDefined()
    await act(async () => manage?.click())
    expect(document.querySelector('[data-slot="story-viewer"]')).toBeNull()
    expect(document.querySelector('[role="dialog"]')?.textContent).toContain('Đổi tên')
    await click('Gỡ khỏi Tin nổi bật')
    await click('Xác nhận gỡ')
    expect(request).toHaveBeenCalledWith('/api/stories/12/highlight', { method: 'DELETE' })
    expect(document.body.textContent).not.toContain('Chuyến đi')
  } finally {
    await act(async () => root.unmount())
    host.remove()
    vi.unstubAllGlobals()
  }
})
it('offers story creation only to the owner of an empty profile', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const request = vi.fn(async () => Response.json([]))
  const create = vi.fn()
  const render = (owner: boolean) => act(async () => {
    root.render(<MemoryRouter><StoryHighlights key={String(owner)} username="owner" request={request} owner={owner} onCreateStory={create} /></MemoryRouter>)
  })
  try {
    await render(false)
    expect(host.querySelector('section')).toBeNull()
    await render(true)
    const trigger = host.querySelector('button')
    expect(trigger?.textContent).toContain('Tạo tin')
    await act(async () => trigger?.click())
    expect(create).toHaveBeenCalledOnce()
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
