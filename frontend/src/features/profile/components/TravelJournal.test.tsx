// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import { checkInEntries } from '../utils/travelEntries'
import { projectTravelJournal } from '../utils/travelJournal'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelTrip } from '../api/travelPassport'
import TravelJournal from './TravelJournal'

vi.mock('../utils/travelJournal', async importOriginal => {
  const actual = await importOriginal<typeof import('../utils/travelJournal')>()
  return { ...actual, projectTravelJournal: vi.fn(actual.projectTravelJournal) }
})
vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())

it('filters journal events, opens the original post and rebuilds only for a changed snapshot', async () => {
  const makePost = (id: number, date: string, place: string): Post => ({
    id, author: 'alice', visibility: 'public', content: '📍 ' + place, likes: 0, liked: false, comments: [], createdAt: date,
  })
  const recent = makePost(1, '2025-01-02', 'Recent place')
  const older = makePost(2, '2024-01-02', 'Older place')
  const checkins = checkInEntries([recent, older])
  const trip: TravelTrip = { id: 'trip', title: 'A trip', destination: 'Hanoi', startDate: '2024-01-01', endDate: '2024-01-03', shared: false, current: false, lookingForCompanion: false }
  const trips = [trip]
  const passport: TravelPassportState = { data: null, catalog: null, busy: false, error: false, retry: vi.fn() }
  const onOpen = vi.fn()
  const t = createUiTranslator('en')
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const render = (rows = checkins) => act(async () => root.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}><TravelJournal passport={{ ...passport }} checkins={rows} trips={trips} onOpen={onOpen}/></UiLocaleContext.Provider>,
  ))
  const click = (label: string) => act(async () => {
    const button = [...host.querySelectorAll('button')].find(el => el.textContent === label)
    expect(button).toBeDefined()
    button!.click()
  })
  try {
    await render()
    expect(host.querySelectorAll('article')).toHaveLength(4)
    const calls = vi.mocked(projectTravelJournal).mock.calls.length
    await click(t('profile.travelLoadedCheckins'))
    expect(host.querySelectorAll('article')).toHaveLength(2)
    await act(async () => {
      const select = host.querySelector('select')!
      select.value = '2024'
      select.dispatchEvent(new Event('change', { bubbles: true }))
    })
    expect(host.querySelectorAll('article')).toHaveLength(1)
    expect(host.textContent).not.toContain('Recent place')
    await click('Older place')
    expect(onOpen).toHaveBeenCalledWith(older)
    await click(t('profile.travelTrips'))
    expect(host.querySelectorAll('article')).toHaveLength(2)
    expect(host.textContent).not.toContain('Older place')
    for (let i = 0; i < 10; i++) await render()
    expect(projectTravelJournal).toHaveBeenCalledTimes(calls)
    const updated = { ...older, content: '📍 Updated place' }
    await render(checkInEntries([recent, updated]))
    expect(projectTravelJournal).toHaveBeenCalledTimes(calls + 1)
    await click(t('profile.travelLoadedCheckins'))
    expect(host.textContent).toContain('Updated place')
    expect(host.textContent).not.toContain('Older place')
    await click('Updated place')
    expect(onOpen).toHaveBeenLastCalledWith(updated)
  } finally { await act(async () => root.unmount()); host.remove() }
})
