// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import PostExperiencePicker from './PostExperiencePicker'
import { EXPERIENCE_TIP_LIMIT } from '../utils/postExtras'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

let root: Root | null = null
let host: HTMLDivElement | null = null
afterEach(() => { act(() => root?.unmount()); host?.remove(); root = null; host = null })

function setup(props: Partial<Parameters<typeof PostExperiencePicker>[0]> = {}) {
  const handlers = { onRating: vi.fn(), onTip: vi.fn(), onClear: vi.fn() }
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  act(() => root!.render(
    <UiLocaleContext.Provider value={{ locale: 'en' }}>
      <PostExperiencePicker rating="" tip="" disabled={false} {...handlers} {...props} />
    </UiLocaleContext.Provider>
  ))
  return { host, ...handlers }
}

function change(element: HTMLInputElement | HTMLTextAreaElement, value: string) {
  const proto = element instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype
  act(() => {
    Object.getOwnPropertyDescriptor(proto, 'value')!.set!.call(element, value)
    element.dispatchEvent(new Event('input', { bubbles: true }))
  })
}

it('selects a half-step rating and toggles it off', () => {
  const { host, onRating } = setup()
  act(() => host.querySelector<HTMLButtonElement>('[aria-label="4.5 out of 5 stars"]')!.click())
  expect(onRating).toHaveBeenCalledWith('4.5')
  const again = setup({ rating: '4.5' })
  act(() => again.host.querySelector<HTMLButtonElement>('[aria-label="4.5 out of 5 stars"]')!.click())
  expect(again.onRating).toHaveBeenCalledWith('')
})

it('forwards the note with its length limit and clears everything', () => {
  const { host, onTip, onClear } = setup()
  const tip = host.querySelector<HTMLTextAreaElement>('textarea')!
  expect(tip.maxLength).toBe(EXPERIENCE_TIP_LIMIT)
  change(tip, 'Go early')
  expect(onTip).toHaveBeenCalledWith('Go early')
  act(() => host.querySelector<HTMLButtonElement>('[aria-label="Remove experience"]')!.click())
  expect(onClear).toHaveBeenCalledTimes(1)
})

it('shows the place hint only while no location is set', () => {
  expect(setup({ hasLocation: false }).host.textContent).toContain('Add a place')
  expect(setup({ hasLocation: true }).host.textContent).not.toContain('Add a place')
})

it('swaps the hint for the required message on public posts', () => {
  const text = setup({ hasLocation: false, placeRequired: true }).host.textContent ?? ''
  expect(text).toContain('Public reviews need a place')
})

it('lets the user jump to Check-in from the panel', () => {
  const onAddPlace = vi.fn()
  const { host } = setup({ hasLocation: false, onAddPlace })
  const button = [...host.querySelectorAll('button')].find(item => item.textContent?.includes('Check in'))!
  act(() => button.click())
  expect(onAddPlace).toHaveBeenCalledTimes(1)
  expect(setup({ hasLocation: true, onAddPlace }).host.textContent).not.toContain('Check in')
})

