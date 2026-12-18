// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import PostTripPicker from './PostTripPicker'

const trips = [
  { id: '1', title: 'Shared trip', destination: 'Hoi An', startDate: '2026-12-12', endDate: '2026-12-17', shared: true, current: false, lookingForCompanion: false },
  { id: '2', title: 'Private trip', destination: 'Hue', startDate: '', endDate: '', shared: false, current: false, lookingForCompanion: false },
]
let result = trips
let cursor: string | null = null
const read = vi.fn((_request: unknown, _owner: string, _signal: AbortSignal, after?: string) => Promise.resolve(after ? { trips: [{ ...trips[0], id: '9', title: 'Older trip' }], nextCursor: null } : { trips: result, nextCursor: cursor }))
vi.mock('../../profile/api/travelPassport', () => ({ readTravelTrips: (...args: Parameters<typeof read>) => read(...args) }))
vi.mock('@/shared/context/ApiContext', () => ({ useApi: () => ({ apiFetch: vi.fn() }) }))
vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

async function render(extra: Partial<React.ComponentProps<typeof PostTripPicker>> = {}) {
  const host = document.createElement('div')
  const root = createRoot(host)
  const onChange = vi.fn()
  const onClear = vi.fn()
  await act(async () => { root.render(<PostTripPicker owner="emma" value="" disabled={false} onChange={onChange} onClear={onClear} {...extra} />) })
  return { host, onChange, onClear, done: () => act(() => root.unmount()) }
}

it('lets only shared trips be picked', async () => {
  result = trips
  const view = await render()
  const buttons = [...view.host.querySelectorAll<HTMLButtonElement>('li button')]
  expect(buttons.map(button => button.disabled)).toEqual([false, true])
  act(() => buttons[0].click())
  expect(view.onChange).toHaveBeenCalledWith(expect.stringContaining('Shared trip'))
  view.done()
})

it('links to the journey tab when no trip is shared', async () => {
  result = [trips[1]]
  const view = await render()
  expect(view.host.querySelector('a')?.getAttribute('href')).toBe('/emma/travel')
  view.done()
})

it('puts the current trip first and loads more pages', async () => {
  result = [trips[0], { ...trips[0], id: '3', title: 'Now trip', current: true }, trips[1]]
  cursor = 'next'
  const view = await render()
  const titles = () => [...view.host.querySelectorAll('li button span.font-medium')].map(node => node.textContent)
  expect(titles()).toEqual(['Now trip', 'Shared trip', 'Private trip'])
  const more = [...view.host.querySelectorAll<HTMLButtonElement>('li button')].find(button => button.textContent === 'Xem thêm')
  expect(more).toBeTruthy()
  await act(async () => { more?.click(); await new Promise(resolve => setTimeout(resolve, 0)) })
  expect(titles()).toContain('Older trip')
  expect(view.host.textContent).not.toContain('Xem thêm')
  cursor = null
  view.done()
})

it('screen mode has a back button, focuses search and closes on Escape', async () => {
  result = trips
  const view = await render({ screen: true })
  const back = view.host.querySelector<HTMLButtonElement>('header button')!
  act(() => back.click())
  expect(view.onClear).toHaveBeenCalledTimes(1)
  const search = view.host.querySelector('input[type="search"]')!
  expect(search).toBeTruthy()
  act(() => { search.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })) })
  expect(view.onClear).toHaveBeenCalledTimes(2)
  view.done()
})
