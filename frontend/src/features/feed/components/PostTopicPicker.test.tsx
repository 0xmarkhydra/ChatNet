// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { ApiContext } from '../../../shared/context/ApiContext'
import { UiLocaleContext } from '@/shared/i18n/locale'
import PostTopicPicker from './PostTopicPicker'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
let root: Root
let host: HTMLDivElement
afterEach(() => { if (root) act(() => root.unmount()); host?.remove(); vi.useRealTimers() })

it('debounces suggestions, selects multiple topics, avoids duplicates and allows removal', async () => {
  vi.useFakeTimers()
  host = document.createElement('div'); document.body.append(host); root = createRoot(host)
  const topics = ['Flutter', 'Flutter Dev', 'AI', 'Web', 'Mobile', 'Design'].map(name => ({key: name.toLowerCase(), name, postCount: 1, authorCount: 1}))
  const apiFetch = vi.fn(async (path: string) => {
    const q = new URL(path, 'https://example.invalid').searchParams.get('q') ?? ''
    return {ok: true, json: async () => topics.filter(item => item.key.includes(q.toLowerCase()))} as Response
  })
  function Harness() {
    const [value, setValue] = useState<string[]>([])
    return <ApiContext.Provider value={{ apiFetch: path => apiFetch(path), pendingRequests:{current:new Set()}, mutationRequests:{current:new Map()} }}><UiLocaleContext.Provider value={{locale:'en'}}><PostTopicPicker showRequired={false} value={value} onChange={setValue} disabled={false} /><output>{JSON.stringify(value)}</output></UiLocaleContext.Provider></ApiContext.Provider>
  }
  await act(async () => root.render(<Harness />))
  const input = host.querySelector('input')!
  function type(value: string) {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', {bubbles:true}))
  }
  await act(async () => { input.focus(); type('fl'); type('flu') })
  await act(async () => vi.advanceTimersByTimeAsync(300))
  expect(apiFetch).toHaveBeenCalledTimes(1)
  expect(apiFetch.mock.calls[0][0]).toContain('q=flu')
  function button(text: string) { return [...host.querySelectorAll('button')].find(b => b.textContent?.trim() === text)! }
  await act(async () => button('Flutter').focus())
  expect(button('Flutter')).toBeDefined()
  await act(async () => {
    button('Flutter').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  })
  expect(button('Flutter')).toBeUndefined()
  expect(document.activeElement).toBe(input)
  await act(async () => input.click())
  await act(async () => vi.advanceTimersByTimeAsync(300))
  await act(async () => button('Flutter').click())
  await act(async () => vi.advanceTimersByTimeAsync(300))
  expect(button('Flutter')).toBeUndefined()
  await act(async () => button('Flutter Dev').click())
  expect(host.querySelector('output')?.textContent).toBe('["Flutter","Flutter Dev"]')
  await act(async () => host.querySelector<HTMLButtonElement>('[aria-label="Remove topic Flutter"]')!.click())
  expect(host.querySelector('output')?.textContent).toBe('["Flutter Dev"]')
  await act(async () => type('Tiếng Việt'))
  await act(async () => { input.dispatchEvent(new KeyboardEvent('keydown', {key: 'Enter', bubbles: true, isComposing: true})) })
  expect(host.querySelector('output')?.textContent).toBe('["Flutter Dev"]')
  for (const name of ['Tiếng Việt', 'AI', 'Web', 'Mobile']) {
    await act(async () => type(name))
    await act(async () => { input.dispatchEvent(new KeyboardEvent('keydown', {key: 'Enter', bubbles: true})) })
  }
  expect(host.querySelector('output')?.textContent).toBe('["Flutter Dev","Tiếng Việt","AI","Web","Mobile"]')
  expect(host.querySelector('input')).toBeNull()
})