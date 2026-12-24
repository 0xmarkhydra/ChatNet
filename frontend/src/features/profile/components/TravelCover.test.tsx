// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import TravelCover from './TravelCover'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())

it('falls back to a sample photo, then to the place name', async () => {
  const host = document.createElement('div')
  const root = createRoot(host)
  await act(async () => root.render(<TravelCover destination="Đà Lạt" src="/broken.jpg" />))
  await act(async () => { host.querySelector('img')!.dispatchEvent(new Event('error')) })
  expect(host.textContent).toContain('CC BY')
  expect(host.querySelector('img')!.getAttribute('src')).toBe('/places/provinces/68.jpg')
  await act(async () => { host.querySelector('img')!.dispatchEvent(new Event('error')) })
  expect(host.querySelector('img')).toBeNull()
  expect(host.textContent).toContain('Đà Lạt')
  await act(async () => root.unmount())
})
