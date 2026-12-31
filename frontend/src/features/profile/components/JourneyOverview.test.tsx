// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import { FootprintPlaces } from './JourneyOverview'
import { projectTravelCheckIns } from '../utils/travelEntries'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const base: Post = { id: 1, author: 'alice', visibility: 'public', content: 'Hello', likes: 0, liked: false, comments: [], createdAt: '2026-12-01T00:00:00Z' }
const photo = (url: string) => ({ kind: 'image' as const, url, storageRef: 'test', name: 'a.jpg', sizeBytes: 10, contentType: 'image/jpeg' })
const posts: Post[] = [
  { ...base, content: '\u{1f4cd} Nha Trang [map:12.25,109.19]', attachments: [photo('/old.jpg'), photo('/old2.jpg')] },
  { ...base, id: 2, createdAt: '2026-12-02T00:00:00Z', content: '\u{1f4cd} Nha Trang [map:12.26,109.20]', attachments: [photo('/new.jpg')] },
  { ...base, id: 3, content: '\u{1f4cd} Hanoi [map:21,105]' },
  { ...base, id: 4, content: 'No check-in', attachments: [photo('/not-a-checkin.jpg')] },
]
it('groups distinct check-in posts, not individual photos, and chooses the newest photo', () => {
  const groups = projectTravelCheckIns([...posts, posts[1]]).footprints
  expect(groups.map(p => [p.label, p.count, p.url])).toEqual([['Nha Trang', 2, '/new.jpg'], ['Hanoi', 1, undefined]])
})
it('shows a long address under the place name', () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  const places = projectTravelCheckIns([{ ...base, content: '\u{1f4cd} Cơm tấm, 21 Doan Tran Nghiep, Hanoi' }]).footprints
  act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'vi' }}><FootprintPlaces places={places} target={null} onOpen={vi.fn()} more={false}/></UiLocaleContext.Provider>))
  expect(host.querySelector('strong')?.textContent).toBe('Cơm tấm')
  expect(host.textContent).toContain('21 Doan Tran Nghiep, Hanoi')
  act(() => root.unmount())
})
it('marks and focuses the targeted footprint card', () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const places = projectTravelCheckIns(posts).footprints
  const originalScroll = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollIntoView')
  const scroll = vi.fn()
  Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', { configurable: true, value: scroll })
  try {
    act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'vi' }}><FootprintPlaces places={places} target={places[1].id} onOpen={vi.fn()} more={false}/></UiLocaleContext.Provider>))
    expect(host.querySelector('[aria-current="location"]')?.textContent).toContain('Hanoi')
    expect(document.activeElement).toBe(host.querySelector('[aria-current="location"]'))
    expect(scroll).toHaveBeenCalled()
  } finally {
    act(() => root.unmount())
    host.remove()
    if (originalScroll) Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', originalScroll)
    else Reflect.deleteProperty(HTMLElement.prototype, 'scrollIntoView')
  }
})
