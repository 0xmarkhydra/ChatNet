// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import JourneyOverview, { FootprintPlaces, groupFootprints } from './JourneyOverview'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const passport: TravelPassportState = { data: null, catalog: null, busy: false, error: false, retry() {} }
const base: Post = { id: 1, author: 'alice', visibility: 'public', content: 'Hello', likes: 0, liked: false, comments: [], createdAt: '2026-12-01T00:00:00Z' }
const photo = (url: string) => ({ kind: 'image' as const, url, storageRef: 'test', name: 'a.jpg', sizeBytes: 10, contentType: 'image/jpeg' })
const posts: Post[] = [
  { ...base, content: '\u{1f4cd} Nha Trang [map:12.25,109.19]', attachments: [photo('/old.jpg'), photo('/old2.jpg')] },
  { ...base, id: 2, createdAt: '2026-12-02T00:00:00Z', content: '\u{1f4cd} Nha Trang [map:12.26,109.20]', attachments: [photo('/new.jpg')] },
  { ...base, id: 3, content: '\u{1f4cd} Hanoi [map:21,105]' },
  { ...base, id: 4, content: 'No check-in', attachments: [photo('/not-a-checkin.jpg')] },
]
it('groups distinct check-in posts, not individual photos, and chooses the newest photo', () => {
  const groups = groupFootprints([...posts, posts[1]])
  expect(groups.map(p => [p.label, p.count, p.url])).toEqual([['Nha Trang', 2, '/new.jpg'], ['Hanoi', 1, undefined]])
})
it('navigates to the matching footprint card and keeps playback out of overview', () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const go = vi.fn()
  const places = groupFootprints(posts)
  const t = createUiTranslator('vi')
  const originalScroll = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollIntoView')
  const scroll = vi.fn()
  Object.defineProperty(HTMLElement.prototype, 'scrollIntoView', { configurable: true, value: scroll })
  try {
    act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'vi' }}><JourneyOverview places={places} passport={passport} mapAction={null} localCount={0} posts={posts} more={false} busy={false} error="" journalCount={3} go={go}/></UiLocaleContext.Provider>))
    const buttons = () => [...host.querySelectorAll('button')]
    expect(host.textContent).toContain(t('profile.previewMyFootprints'))
    expect(buttons().some(b => b.getAttribute('aria-label') === t('profile.travelPlay'))).toBe(false)
    act(() => buttons().find(b => b.getAttribute('aria-label') === t('profile.travelNextPlaces'))!.click())
    expect(host.querySelector('h2')?.textContent).toBe('Hanoi')
    act(() => buttons().find(b => b.textContent?.includes(t('profile.previewCheckIns')))!.click())
    expect(go).toHaveBeenCalledWith('places', places[1].id)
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
