// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { expect, it, vi } from 'vitest'
import type { Session } from '../../../shared/types/session'
import MarketSection from './MarketSection'

vi.mock('../../../shared/ui/useSlidingPill', () => ({
  default: () => ({ hostRef: { current: null }, activeRef: { current: null }, pillRef: { current: null } }),
}))

it.each([
  ['/marketplace?view=orders', true],
  ['/marketplace', false],
  ['/marketplace?view=unknown', false],
])('%s opens on the order list: %s', async (url, orders) => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const session: Session = { token: 'test', sessionId: 'a', user: { id: 1, email: 'test@example.com', username: 'me', displayName: 'Me' } }
  const request = async (path: string) => Response.json(
    path.endsWith('/cart') ? { items: [] } : path.endsWith('/orders') ? { orders: [] } : { products: [] })
  try {
    await act(async () => root.render(<MemoryRouter initialEntries={[url]}>
      <MarketSection searchQuery="" apiFetch={request} session={session} switchTab={() => {}} />
    </MemoryRouter>))
    await act(async () => { await vi.dynamicImportSettled() })
    expect(host.querySelector('button[aria-pressed="true"]')).not.toBeNull()
    expect(host.querySelector('button[aria-pressed="true"]')!.textContent!.includes('Đơn hàng')).toBe(orders)
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
})
