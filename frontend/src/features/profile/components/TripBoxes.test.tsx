// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, expect, it, vi } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { TripCosts } from './TripBoxes'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const trip: TravelTrip = { id: 'costs', title: 'Hội An', destination: 'Hội An', startDate: '2026-12-01', endDate: '2026-12-02', current: false, shared: false, lookingForCompanion: false }

it('sends amounts in minor units split between the owner and accepted members', async () => {
  const t = createUiTranslator('en')
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  let sent: unknown
  const request = vi.fn(async (path: string, init?: RequestInit) => {
    if (init?.method === 'POST') sent = JSON.parse(String(init.body))
    if (path.endsWith('/members')) return Response.json([{ username: 'linh', accepted: true }, { username: 'nam', accepted: false }])
    if (path.endsWith('/profile')) return Response.json({ id: path.includes('linh') ? 2 : 1 })
    return Response.json({ items: [], budgets: [], nextOffset: 0 })
  })
  const type = (label: string, value: string) => act(() => {
    const input = host.querySelector<HTMLInputElement>(`input[aria-label="${label}"]`)!
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  try {
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>
      <TripCosts request={request} trip={trip} username="owner" people={2} past={false} />
    </UiLocaleContext.Provider>))
    act(() => {
      const select = host.querySelector('select')!
      select.value = 'USD'
      select.dispatchEvent(new Event('change', { bubbles: true }))
    })
    type(t('profile.tripCostName'), 'Hotel')
    type(t('profile.tripCostAmount'), '12.5')
    await act(async () => host.querySelector('form')!.requestSubmit())
    expect(sent).toMatchObject({ name: 'Hotel', amountMinor: 1250, currency: 'USD', paidBy: 1, splitMethod: 'equal', participants: [{ userId: 1 }, { userId: 2 }] })
  } finally {
    await act(async () => root.unmount())
    host.remove()
  }
})
