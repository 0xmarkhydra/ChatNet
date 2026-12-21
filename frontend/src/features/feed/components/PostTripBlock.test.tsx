// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import PostTripBlock from './PostTripBlock'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

function render(trip: string, onRemove?: () => void) {
  const host = document.createElement('div')
  const root = createRoot(host)
  act(() => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><PostTripBlock trip={trip} author="emma" onRemove={onRemove} /></UiLocaleContext.Provider>))
  return { host, done: () => act(() => root.unmount()) }
}

it('shows title, destination, dates, day count and a journey link', () => {
  const view = render('Hoi An trip · Hoi An · 2026-12-12–2026-12-17')
  const block = view.host.querySelector('[data-slot="post-trip"]')!
  expect(block.textContent).toContain('Hoi An trip')
  expect(block.textContent).toContain('6 days')
  expect(block.querySelector('a')?.getAttribute('href')).toBe('/emma/travel')
  view.done()
})

it('renders nothing without a trip', () => {
  const view = render('')
  expect(view.host.innerHTML).toBe('')
  view.done()
})

it('shows a status label for a finished trip', () => {
  const view = render('Hoi An trip · Hoi An · 2020-01-01–2020-01-03')
  expect(view.host.querySelector('[data-slot="post-trip-status"]')?.textContent).toBe('Completed')
  view.done()
})

it('omits the status label when the trip has no dates', () => {
  const view = render('Hoi An trip · Hoi An')
  expect(view.host.querySelector('[data-slot="post-trip-status"]')).toBeNull()
  view.done()
})

it('swaps the journey link for a remove button in the composer', () => {
  const onRemove = vi.fn()
  const view = render('Hoi An trip · Hoi An', onRemove)
  expect(view.host.querySelector('a')).toBeNull()
  act(() => view.host.querySelector('button')!.click())
  expect(onRemove).toHaveBeenCalledTimes(1)
  view.done()
})

it('shows the companion label for a trip that has not finished, not for a past one', () => {
  const soon = render('Hoi An trip · Hoi An · 2099-01-01–2099-01-03 · 🤝')
  expect(soon.host.querySelector('[data-slot="post-trip-companion"]')?.textContent).toBe('Looking for travel companions')
  soon.done()
  const past = render('Hoi An trip · Hoi An · 2020-01-01–2020-01-03 · 🤝')
  expect(past.host.querySelector('[data-slot="post-trip-companion"]')).toBeNull()
  past.done()
})
