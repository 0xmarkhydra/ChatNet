// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../types'
import PostLocationTag from './PostLocationTag'

it('distinguishes device location from selected check-in without exposing raw GPS in map links', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const post = { visibility: 'public', content: '📍 Hồ Hoàn Kiếm, Hà Nội\nHello',
    publishLocation: { latitude: 21.123456, longitude: 105.987654, accuracy: 10,
      capturedAt: '2026-12-04T08:00:00Z', placeName: 'Phường Cầu Giấy, Hà Nội, Việt Nam' },
  } as Post
  const render = (value: Post) => act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'vi' }}><PostLocationTag post={value} /></UiLocaleContext.Provider>))
  try {
    render(post)
    const gps = host.querySelector<HTMLAnchorElement>('[data-source="gps"]')!
    const chosen = host.querySelector<HTMLAnchorElement>('[data-source="checkin"]')!
    expect(gps.textContent).not.toContain('GPS')
    expect(gps.querySelector('.lucide-map-pin')).not.toBeNull()
    expect(gps.getAttribute('aria-label')).toContain('Vị trí từ thiết bị')
    expect(gps.parentElement?.classList.contains('flex-wrap')).toBe(true)
    expect(gps.classList.contains('bg-primary/10')).toBe(true)
    expect(chosen.classList.contains('bg-muted')).toBe(true)
    for (const link of [gps, chosen]) {
      expect(link.classList.contains('rounded-full')).toBe(true)
      expect(link.classList.contains('border-0')).toBe(true)
      expect(link.classList.contains('max-w-full')).toBe(true)
      expect(link.classList.contains('whitespace-nowrap')).toBe(true)
      expect(link.querySelector('[data-slot="location-name"]')?.classList.contains('truncate')).toBe(true)
      expect(link.querySelector('.flex-col')).toBeNull()
      expect(link.classList.contains('w-full')).toBe(false)
    }
    expect(gps.textContent).toContain('Phường Cầu Giấy, Hà Nội, Việt Nam')
    expect(gps.textContent).toContain('Hà Nội, Việt Nam')
    expect(gps.classList.contains('text-primary')).toBe(true)
    expect(gps.href).not.toContain('21.123456')
    expect(chosen.textContent).toContain('Check-in ·')
    expect(chosen.getAttribute('aria-label')).toContain('Check-in tự chọn')
    expect(chosen.textContent).toContain('Hồ Hoàn Kiếm')
    expect(chosen.href).not.toBe(gps.href)
    render({ ...post, visibility: 'private' })
    expect(host.querySelector('[data-source="gps"]')).toBeNull()
    expect(host.querySelector('[data-source="checkin"]')).not.toBeNull()
    render({ ...post, content: '', publishLocation: { ...post.publishLocation!, placeName: undefined } })
    expect(host.textContent).toContain('Vị trí gần đúng')
    expect(host.textContent).not.toContain('21.123456')
    render({ ...post, place: {id:'vn-01', name:'Hà Nội'} })
    expect(host.querySelector('a[href*="tab=places"]')?.getAttribute('href')).toBe('/discover?tab=places&place=vn-01')
    expect(host.querySelector('[data-source="checkin"]')).toBeNull()
    render({ ...post, visibility: 'private', content: '', place: {id:'vn-01',name:'Hà Nội'} })
    expect(host.querySelector('a[href*="tab=places"]')).toBeNull()
    expect(host.querySelector('[data-slot="post-location"]')).toBeNull()
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
  }
})
it('puts a note-less rating before the check-in and leaves it to the note box otherwise', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const render = (post: Post) => act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><PostLocationTag post={post} /></UiLocaleContext.Provider>))
  try {
    render({ visibility: 'public', content: '📍 Cafe Giang, Hanoi\n⭐ 4.5/5\nNice' } as Post)
    expect(host.firstElementChild?.firstElementChild?.getAttribute('data-slot')).toBe('post-rating')
    render({ visibility: 'public', content: '⭐ 4/5' } as Post)
    expect(host.querySelector('[data-slot="post-rating"]')).not.toBeNull()
    render({ visibility: 'public', content: '⭐ 4/5\n💡 Go early\nNice' } as Post)
    expect(host.innerHTML).toBe('')
  } finally {
    act(() => root.unmount())
  }
})
