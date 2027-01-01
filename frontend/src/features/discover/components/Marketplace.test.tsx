// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import Marketplace from './Marketplace'
import { UiLocaleContext } from '@/shared/i18n/locale'

vi.mock('../../../shared/ui/useSlidingPill', () => ({
  default: () => ({ hostRef: { current: null }, activeRef: { current: null }, pillRef: { current: null } }),
}))

let root: Root
let host: HTMLDivElement
const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT

function response(path: string, products: { id: number; sellerId: number; title: string; description: string; priceAmount: number; priceUnit: string; stock: number; status: 'published' }[] = []) {
  return Response.json(path === '/api/marketplace/cart?limit=200&versioned=1' ? { items: [] } : path.endsWith('/orders') ? { orders: [] } : { products })
}

const product = { id: 42, sellerId: 2, title: 'Bàn học', description: '', priceAmount: 1000, priceUnit: 'VND', stock: 1, status: 'published' as const }

beforeEach(() => {
  (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})

afterEach(async () => {
  await act(async () => root.unmount())
  host.remove();
  (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
  vi.restoreAllMocks()
})

describe('Marketplace cart pagination', () => {
  const firstPage = '/api/marketplace/cart?limit=200&versioned=1'
  const nextPage = firstPage + '&cursor=' + encodeURIComponent('2026-12-29T00:00:00Z/501')
  const lines = Array.from({ length: 201 }, (_, i) => ({
    ...product, id: 701 - i, title: 'Cart item ' + i, quantity: 1,
  }))
  const cartTab = () => [...host.querySelectorAll<HTMLButtonElement>('nav button')]
    .find(button => button.textContent?.includes('Giỏ'))
  const checkout = () => [...host.querySelectorAll<HTMLButtonElement>('button')]
    .find(button => button.textContent === 'Lưu yêu cầu đặt hàng (chưa thanh toán)')

  it('commits all pages together, blocks checkout during a failed refresh, and recovers on retry', async () => {
    let mode: 'old' | 'pending' | 'fresh' = 'old'
    let rejectPage: ((reason: Error) => void) | undefined
    const pending = new Promise<Response>((_, reject) => { rejectPage = reject })
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'POST') throw new Error('Unexpected checkout')
      if (path === firstPage) return Response.json(mode === 'old'
        ? { items: [{ ...product, quantity: 1 }], nextCursor: null }
        : { items: lines.slice(0, 200), nextCursor: '2026-12-29T00:00:00Z/501', cartVersion: 'stable' })
      if (path === nextPage) return mode === 'pending' ? pending : Response.json({ items: lines.slice(200), nextCursor: null, cartVersion: 'stable' })
      return response(path)
    })
    await act(async () => root.render(<Marketplace userId={901} searchQuery="" request={request} />))
    await act(async () => cartTab()?.click())
    expect(checkout()?.disabled).toBe(false)
    expect(host.textContent).toContain('Bàn học')
    mode = 'pending'
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(request.mock.calls.some(([path]) => path === nextPage)).toBe(true)
    expect(checkout()?.disabled).toBe(true)
    expect(host.textContent).not.toContain('Cart item 0')
    await act(async () => checkout()?.click())
    await act(async () => rejectPage?.(new Error('page unavailable')))
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('page unavailable')
    expect(checkout()?.disabled).toBe(true)
    expect(host.textContent).toContain('Bàn học')
    expect(host.textContent).not.toContain('Cart item 0')
    mode = 'fresh'
    const retry = [...host.querySelectorAll<HTMLButtonElement>('button')].find(button => button.textContent === 'Thử tải dữ liệu')
    await act(async () => retry?.click())
    expect(cartTab()?.textContent).toContain('(201)')
    expect(host.textContent).toContain('Cart item 200')
    expect(host.textContent).not.toContain('Bàn học')
    expect(checkout()?.disabled).toBe(false)
    expect(request.mock.calls.filter(([, init]) => init?.method === 'POST')).toHaveLength(0)
  })


  it('allows explicit checkout of all 201 paged rows without truncating the journal', async () => {
    const entries = new Map<string, string>()
    const fakeLocalStorage = {
      getItem: (key: string) => entries.get(key) ?? null,
      setItem: (key: string, value: string) => { entries.set(key, value) },
      removeItem: (key: string) => { entries.delete(key) },
    }
    const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage')
    Object.defineProperty(window, 'localStorage', { configurable: true, value: fakeLocalStorage })
    const journalKey = 'chatnet:mutation-queue:v1:1994'
    const intentKey = 'chatnet.checkout-intent.v1:1994:2'
    window.sessionStorage.removeItem(intentKey)
    let submitted = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        submitted++
        const records = JSON.parse(entries.get(journalKey) ?? '[]')
        expect(records).toHaveLength(1)
        expect(records[0].fingerprint.split('|')).toHaveLength(201)
        expect(records[0].fingerprint.length).toBeGreaterThan(500)
        expect(JSON.parse(String(init.body)).idempotencyKey).toBe(records[0].idempotencyKey)
        return Response.json({ id: 191 }, { status: 201 })
      }
      if (path === firstPage) return Response.json({ items: lines.slice(0, 200), nextCursor: '2026-12-29T00:00:00Z/501', cartVersion: 'stable' })
      if (path === nextPage) return Response.json({ items: lines.slice(200), nextCursor: null, cartVersion: 'stable' })
      return response(path)
    })
    try {
      await act(async () => root.render(<Marketplace userId={1994} searchQuery="" request={request} />))
      await act(async () => cartTab()?.click())
      expect(cartTab()?.textContent).toContain('(201)')
      expect(submitted).toBe(0)
      await act(async () => checkout()?.click())
      expect(submitted).toBe(1)
      expect(entries.get(journalKey)).toBeUndefined()
      expect(window.sessionStorage.getItem(intentKey)).toBeNull()
    } finally {
      window.sessionStorage.removeItem(intentKey)
      if (descriptor) Object.defineProperty(window, 'localStorage', descriptor)
      else Reflect.deleteProperty(window, 'localStorage')
    }
  })

  it('publishes only the restarted cart when another device changes a quantity during pagination', async () => {
    let attempt = 0
    const latest = [{ ...lines[200], title: 'Updated by another device', quantity: 2, stock: 3 }, ...lines.slice(0, 200)]
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method && init.method !== 'GET') throw new Error('Unexpected write')
      if (path === firstPage) {
        attempt++
        return Response.json({ items: (attempt === 1 ? lines : latest).slice(0, 200), nextCursor: '2026-12-29T00:00:00Z/501', cartVersion: attempt === 1 ? 'old' : 'fresh' })
      }
      if (path === nextPage) return Response.json({ items: latest.slice(200), nextCursor: null, cartVersion: 'fresh' })
      return response(path)
    })
    await act(async () => root.render(<Marketplace userId={905} searchQuery="" request={request} />))
    await act(async () => cartTab()?.click())
    expect(attempt).toBe(2)
    expect(cartTab()?.textContent).toContain('(201)')
    expect(host.textContent).toContain('Updated by another device')
    expect(host.textContent).not.toContain('Cart item 200')
    expect(checkout()?.disabled).toBe(false)
    expect(request.mock.calls.filter(([path]) => path.startsWith(firstPage))).toHaveLength(4)
  })

  it('never requests another page or publishes the old cart after an account switch', async () => {
    let resolveOld: ((value: Response) => void) | undefined
    const pending = new Promise<Response>(resolve => { resolveOld = resolve })
    const oldRequest = vi.fn(async (path: string) => {
      if (path === firstPage) return Response.json({ items: lines.slice(0, 200), nextCursor: '2026-12-29T00:00:00Z/501', cartVersion: 'stable' })
      if (path === nextPage) return pending
      return response(path)
    })
    const newRequest = vi.fn(async (path: string) => response(path))
    await act(async () => root.render(<Marketplace userId={902} searchQuery="" request={oldRequest} />))
    expect(oldRequest.mock.calls.some(([path]) => path === nextPage)).toBe(true)
    await act(async () => root.render(<Marketplace userId={903} searchQuery="" request={newRequest} />))
    await act(async () => resolveOld?.(Response.json({ items: lines.slice(0, 200).map(x => ({ ...x, id: x.id + 1000 })), nextCursor: 'another' })))
    expect(oldRequest.mock.calls.filter(([path]) => path.startsWith(firstPage))).toHaveLength(2)
    expect(newRequest.mock.calls.filter(([path]) => path.startsWith(firstPage))).toHaveLength(1)
    await act(async () => cartTab()?.click())
    expect(cartTab()?.textContent).toContain('(0)')
    expect(host.textContent).not.toContain('Cart item')
    expect(checkout()).toBeUndefined()
  })

  it.each([
    ['vi', 'Giỏ hàng chưa tải đầy đủ'],
    ['en', 'Your cart is not fully loaded'],
    ['zh', '购物车尚未完整加载'],
    ['ja', 'カートの読み込みが完了していません'],
    ['ko', '장바구니가 모두 로드되지 않았습니다'],
  ])('fails closed for an ambiguous full legacy page in locale %s', async (locale, message) => {
    const request = vi.fn(async (path: string) => path === firstPage
      ? Response.json({ items: lines.slice(0, 200) })
      : response(path))
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale }}>
      <Marketplace userId={904} searchQuery="" request={request} />
    </UiLocaleContext.Provider>))
    expect(host.querySelector('[role="alert"]')?.textContent).toContain(message)
    expect(host.textContent).not.toContain('Cart item')
    expect(checkout()).toBeUndefined()
  })
})

describe('Marketplace read fallback', () => {
  it('shows loading, then an error instead of false empty states, and recovers on retry', async () => {
    let releaseFirstRequest: (() => void) | undefined
    const pending = new Promise<void>((resolve) => { releaseFirstRequest = resolve })
    const request = vi.fn(async (path: string) => {
      if (request.mock.calls.length <= 4) {
        await pending
        throw new TypeError('Failed to fetch')
      }
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    await act(async () => {
      root.render(<Marketplace searchQuery="" userId={1} request={request} />)
    })
    expect(host.querySelector('[role="status"]')?.textContent).toContain('Đang tải dữ liệu chợ')
    expect(host.textContent).not.toContain('Chưa có sản phẩm được đăng')
    await act(async () => releaseFirstRequest?.())
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Failed to fetch')
    expect(host.textContent).not.toContain('Chưa có sản phẩm được đăng')
    const retry = Array.from(host.querySelectorAll('button')).find((button) => button.textContent === 'Thử tải dữ liệu')
    expect(retry).toBeTruthy()
    await act(async () => retry?.click())
    expect(host.textContent).toContain('Bàn học')
    expect(host.querySelector('[role="alert"]')).toBeNull()
  })

  it('preserves the loaded catalog when a cart mutation fails without retrying the write', async () => {
    const request = vi.fn((path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') return Promise.reject(new TypeError('Mất kết nối'))
      return Promise.resolve(response(path, path.endsWith('/products') ? [product] : []))
    })
    await act(async () => {
      root.render(<Marketplace searchQuery="" userId={1} request={request} />)
    })
    expect(host.textContent).toContain('Bàn học')
    const add = Array.from(host.querySelectorAll('button')).find((button) => button.textContent === 'Thêm vào giỏ')
    expect(add).toBeTruthy()
    await act(async () => add?.click())
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Mất kết nối')
    expect(host.textContent).toContain('Bàn học')
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
  })

  it('does not send duplicate cart mutations from rapid repeated clicks', async () => {
    let finishWrite: (() => void) | undefined
    const pendingWrite = new Promise<void>((resolve) => { finishWrite = resolve })
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') {
        await pendingWrite
        return Response.json({})
      }
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    const add = Array.from(host.querySelectorAll('button')).find((button) => button.textContent === 'Thêm vào giỏ')
    expect(add).toBeTruthy()
    await act(async () => {
      add?.click()
      add?.click()
    })
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
    await act(async () => finishWrite?.())
    expect(host.textContent).toContain('Bàn học')
  })

  it('ignores a stale failed retry after a newer successful refresh', async () => {
    let rejectOld: ((reason: Error) => void) | undefined
    const older = new Promise<Response>((_, reject) => { rejectOld = reject })
    let reads = 0
    let writes = 0
    const request = vi.fn((path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') {
        writes += 1
        return writes === 1
          ? Promise.reject(new Error('Không cập nhật được giỏ'))
          : Promise.resolve(Response.json({}))
      }
      reads += 1
      if (reads > 4 && reads <= 8) return older
      return Promise.resolve(response(path, path.endsWith('/products') ? [product] : []))
    })
    const button = (label: string) => Array.from(host.querySelectorAll('button'))
      .find((item) => item.textContent === label)

    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => button('Thêm vào giỏ')?.click())
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Không cập nhật được giỏ')
    await act(async () => button('Thử tải dữ liệu')?.click())
    await act(async () => button('Thêm vào giỏ')?.click())
    expect(writes).toBe(2)
    expect(host.querySelector('[role="alert"]')).toBeNull()
    await act(async () => rejectOld?.(new Error('Lỗi phản hồi cũ')))
    expect(host.querySelector('[role="alert"]')).toBeNull()
    expect(host.textContent).toContain('Bàn học')
  })

  it('coalesces rapid read-retry clicks into one group of requests', async () => {
    let completeRetry: (() => void) | undefined
    const pending = new Promise<void>((resolve) => { completeRetry = resolve })
    const request = vi.fn(async (path: string) => {
      if (request.mock.calls.length <= 4) throw new Error('Không tải được dữ liệu')
      await pending
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    const retry = Array.from(host.querySelectorAll('button')).find((button) => button.textContent === 'Thử tải dữ liệu')
    expect(retry).toBeTruthy()
    await act(async () => {
      retry?.click()
      retry?.click()
    })
    expect(request).toHaveBeenCalledTimes(8)
    await act(async () => completeRetry?.())
    expect(host.textContent).toContain('Bàn học')
    expect(host.querySelector('[role="alert"]')).toBeNull()
  })

  it('resets account-specific marketplace view when switching users', async () => {
    const request = vi.fn(async (path: string) => response(path))
    const selectTab = (text: string) => Array.from(host.querySelectorAll<HTMLButtonElement>('nav button'))
      .find((button) => button.textContent?.includes(text))
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => selectTab('Bán hàng')?.click())
    expect(host.querySelector('form')).not.toBeNull()
    await act(async () => root.render(<Marketplace searchQuery="" userId={2} request={request} />))
    expect(host.querySelector('form')).toBeNull()
    expect(host.textContent).toContain('Chưa có sản phẩm được đăng')
  })

  it('clears a previous account draft when the active user changes', async () => {
    const request = vi.fn(async (path: string) => response(path))
    const sell = () => Array.from(host.querySelectorAll<HTMLButtonElement>('nav button'))
      .find((button) => button.textContent?.includes('Bán hàng'))
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => sell()?.click())
    const title = host.querySelector('form input') as HTMLInputElement
    expect(title).not.toBeNull()
    await act(async () => {
      const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set
      setter?.call(title, 'Bản nháp riêng tài khoản 1')
      title.dispatchEvent(new Event('input', { bubbles: true }))
    })
    expect(title.value).toBe('Bản nháp riêng tài khoản 1')
    await act(async () => root.render(<Marketplace searchQuery="" userId={2} request={request} />))
    await act(async () => sell()?.click())
    expect((host.querySelector('form input') as HTMLInputElement).value).toBe('')
  })

  it('announces a pending mutation without losing the existing catalog', async () => {
    let finishWrite: (() => void) | undefined
    const pending = new Promise<void>((resolve) => { finishWrite = resolve })
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') {
        await pending
        return Response.json({})
      }
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    const add = Array.from(host.querySelectorAll<HTMLButtonElement>('button')).find((button) => button.textContent === 'Thêm vào giỏ')
    await act(async () => add?.click())
    expect(host.querySelector('[role="status"]')?.textContent).toContain('Đang xử lý')
    expect(add?.disabled).toBe(true)
    expect(host.textContent).toContain('Bàn học')
    await act(async () => finishWrite?.())
    expect(host.textContent).not.toContain('Đang xử lý')
  })

  it('ignores a previous account mutation failure after switching users', async () => {
    let rejectWrite: ((error: Error) => void) | undefined
    const pending = new Promise<Response>((_, reject) => { rejectWrite = reject })
    const request = vi.fn((path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') return pending
      return Promise.resolve(response(path, path.endsWith('/products') ? [product] : []))
    })
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    const add = Array.from(host.querySelectorAll<HTMLButtonElement>('button')).find((button) => button.textContent === 'Thêm vào giỏ')
    await act(async () => add?.click())
    await act(async () => root.render(<Marketplace searchQuery="" userId={2} request={request} />))
    await act(async () => rejectWrite?.(new Error('Lỗi riêng tài khoản 1')))
    expect(host.textContent).not.toContain('Lỗi riêng tài khoản 1')
    expect(host.querySelector('[role="alert"]')).toBeNull()
    expect(host.textContent).toContain('Bàn học')
  })

  it('shows a non-blocking read-refresh status while preserving the previous catalog', async () => {
    let finishRefresh: (() => void) | undefined
    const pending = new Promise<void>((resolve) => { finishRefresh = resolve })
    let reads = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') throw new Error('Lỗi ghi giỏ hàng')
      reads += 1
      if (reads > 4) await pending
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const button = (label: string) => Array.from(host.querySelectorAll<HTMLButtonElement>('button'))
      .find((item) => item.textContent === label)
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => button('Thêm vào giỏ')?.click())
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Lỗi ghi giỏ hàng')
    await act(async () => button('Thử tải dữ liệu')?.click())
    expect(host.querySelector('[role="status"]')?.textContent).toContain('Đang cập nhật dữ liệu chợ')
    expect(host.textContent).toContain('Bàn học')
    expect(host.querySelector('[role="alert"]')).toBeNull()
    await act(async () => finishRefresh?.())
    expect(host.textContent).not.toContain('Đang cập nhật dữ liệu chợ')
    expect(host.textContent).toContain('Bàn học')
  })

  it('ends refresh progress on read failure and keeps the previous catalog for another retry', async () => {
    let failRefresh: ((error: Error) => void) | undefined
    const pending = new Promise<Response>((_, reject) => { failRefresh = reject })
    let reads = 0
    const request = vi.fn((path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') return Promise.reject(new Error('Lỗi ghi'))
      reads += 1
      if (reads > 4) return pending
      return Promise.resolve(response(path, path.endsWith('/products') ? [product] : []))
    })
    const button = (label: string) => Array.from(host.querySelectorAll<HTMLButtonElement>('button'))
      .find((item) => item.textContent === label)
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => button('Thêm vào giỏ')?.click())
    await act(async () => button('Thử tải dữ liệu')?.click())
    expect(host.textContent).toContain('Đang cập nhật dữ liệu chợ')
    await act(async () => failRefresh?.(new Error('Mất mạng khi cập nhật')))
    expect(host.textContent).not.toContain('Đang cập nhật dữ liệu chợ')
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Mất mạng khi cập nhật')
    expect(host.textContent).toContain('Bàn học')
    expect(button('Thử tải dữ liệu')).toBeTruthy()
  })

  it('announces the selected marketplace panel to assistive technology', async () => {
    const request = vi.fn(async (path: string) => response(path))
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    const nav = Array.from(host.querySelectorAll<HTMLButtonElement>('nav button'))
    expect(nav).toHaveLength(4)
    expect(nav.map(button => button.getAttribute('aria-pressed'))).toEqual(['true', 'false', 'false', 'false'])
    await act(async () => nav[1].click())
    expect(nav.map(button => button.getAttribute('aria-pressed'))).toEqual(['false', 'true', 'false', 'false'])
    expect(host.textContent).toContain('Giỏ hàng đang trống')
    await act(async () => nav[3].click())
    expect(nav.map(button => button.getAttribute('aria-pressed'))).toEqual(['false', 'false', 'false', 'true'])
    expect(host.querySelector('form')).not.toBeNull()
  })

  it('preserves Marketplace search when recovering from a read failure', async () => {
    let attempts = 0
    const request = vi.fn(async (path: string) => {
      attempts += 1
      if (attempts <= 4) throw new Error('Không kết nối được')
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    await act(async () => root.render(<Marketplace searchQuery="không có" userId={1} request={request} />))
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Không kết nối được')
    await act(async () => root.render(<Marketplace searchQuery="BÀN" userId={1} request={request} />))
    const retry = Array.from(host.querySelectorAll<HTMLButtonElement>('button'))
      .find(button => button.textContent === 'Thử tải dữ liệu')
    await act(async () => retry?.click())
    expect(host.textContent).toContain('Bàn học')
    expect(host.querySelector('[role="alert"]')).toBeNull()
    await act(async () => root.render(<Marketplace searchQuery="không có" userId={1} request={request} />))
    expect(host.textContent).toContain('Không tìm thấy sản phẩm phù hợp')
    expect(host.textContent).not.toContain('Bàn học')
  })

  it('ends an obsolete pending retry when a successful mutation refresh supersedes it', async () => {
    let completeOldRetry: (() => void) | undefined
    const oldRetry = new Promise<void>(resolve => { completeOldRetry = resolve })
    let reads = 0
    let writes = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'PUT') {
        writes += 1
        if (writes === 1) throw new Error('Lỗi ghi')
        return Response.json({})
      }
      reads += 1
      if (reads > 4 && reads <= 8) await oldRetry
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const button = (label: string) => Array.from(host.querySelectorAll<HTMLButtonElement>('button'))
      .find(item => item.textContent === label)
    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    await act(async () => button('Thêm vào giỏ')?.click())
    await act(async () => button('Thử tải dữ liệu')?.click())
    expect(host.textContent).toContain('Đang cập nhật dữ liệu chợ')
    await act(async () => button('Thêm vào giỏ')?.click())
    expect(writes).toBe(2)
    expect(host.textContent).not.toContain('Đang cập nhật dữ liệu chợ')
    expect(host.textContent).toContain('Bàn học')
    await act(async () => completeOldRetry?.())
    expect(host.querySelector('[role="alert"]')).toBeNull()
    expect(host.textContent).not.toContain('Đang cập nhật dữ liệu chợ')
  })

  it('ignores the previous user response after switching users', async () => {
    let resolveOld: ((value: Response) => void) | undefined
    const old = new Promise<Response>((resolve) => { resolveOld = resolve })
    const request = vi.fn((path: string) => {
      if (request.mock.calls.length <= 4) return old
      return Promise.resolve(response(path))
    })
    await act(async () => {
      root.render(<Marketplace searchQuery="" userId={1} request={request} />)
    })
    await act(async () => {
      root.render(<Marketplace searchQuery="" userId={2} request={request} />)
    })
    expect(host.textContent).toContain('Chưa có sản phẩm được đăng')
    await act(async () => resolveOld?.(Response.json({ products: [product], items: [], orders: [] })))
    expect(host.textContent).not.toContain('Bàn học')
    expect(host.textContent).toContain('Chưa có sản phẩm được đăng')
  })

  it('filters catalog by the shared header search without refetching products', async () => {
    const anotherProduct = { ...product, id: 43, title: 'Ghế văn phòng', description: 'Ghế xoay' }
    const request = vi.fn(async (path: string) =>
      response(path, path.endsWith('/products') ? [product, anotherProduct] : []))

    await act(async () => root.render(<Marketplace searchQuery="" userId={1} request={request} />))
    expect(host.textContent).toContain('Bàn học')
    expect(host.textContent).toContain('Ghế văn phòng')
    const initialCalls = request.mock.calls.length

    await act(async () => root.render(<Marketplace searchQuery="bàn" userId={1} request={request} />))
    expect(host.textContent).toContain('Bàn học')
    expect(host.textContent).not.toContain('Ghế văn phòng')
    expect(request).toHaveBeenCalledTimes(initialCalls)

    await act(async () => root.render(<Marketplace searchQuery="không tồn tại" userId={1} request={request} />))
    expect(host.textContent).toContain('Không tìm thấy sản phẩm phù hợp.')
    expect(request).toHaveBeenCalledTimes(initialCalls)
  })
  it('retries a checkout with the identical buyer idempotency key after an ambiguous network error', async () => {
    const keys: string[] = []
    let attempts = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        const body = JSON.parse(String(init.body)) as { sellerId: number; idempotencyKey: string }
        expect(body.sellerId).toBe(2)
        keys.push(body.idempotencyKey)
        if (++attempts === 1) throw new TypeError('ACK lost after commit')
        return Response.json({ id: 81, status: 'payment_pending' })
      }
      if (path === '/api/marketplace/cart?limit=200&versioned=1') return Response.json({ items: [{ ...product, quantity: 1 }] })
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    try {
      await act(async () => root.render(<Marketplace searchQuery="" userId={78} request={request} />))
      const cartTab = Array.from(host.querySelectorAll<HTMLButtonElement>('nav button'))
        .find(button => button.textContent?.includes('Giỏ'))
      await act(async () => cartTab?.click())
      const checkout = () => Array.from(host.querySelectorAll<HTMLButtonElement>('button'))
        .find(button => button.textContent === 'Lưu yêu cầu đặt hàng (chưa thanh toán)')
      expect(checkout()).toBeTruthy()
      await act(async () => checkout()?.click())
      expect(host.querySelector('[role="alert"]')?.textContent).toContain('Chưa xác nhận được yêu cầu đặt hàng')
      await act(async () => checkout()?.click())
      expect(keys).toHaveLength(2)
      expect(keys[1]).toBe(keys[0])
      expect(host.textContent).toContain('Đã lưu yêu cầu #81')
      const persisted = window.sessionStorage.getItem('chatnet.checkout-intent.v1:78:2')
      expect(persisted).toBeNull()
    } finally {
      window.sessionStorage.removeItem('chatnet.checkout-intent.v1:78:2')
    }
  })

  it('settles a lost reply with the old key after the server emptied the cart', async () => {
    const keys: string[] = []
    const signatures: string[] = []
    let items = [{ ...product, quantity: 1 }]
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        const body = JSON.parse(String(init.body)) as { idempotencyKey: string; cartSignature: string }
        keys.push(body.idempotencyKey)
        signatures.push(body.cartSignature)
        if (keys.length === 1) {
          items = []
          throw new TypeError('ACK lost after commit')
        }
        return Response.json({ id: 82 })
      }
      if (path.startsWith('/api/marketplace/cart')) return Response.json({ items })
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const click = async (label: string) => {
      const button = [...host.querySelectorAll<HTMLButtonElement>('button')].find(b => b.textContent?.includes(label))
      expect(button, label).toBeDefined()
      await act(async () => button?.click())
    }
    try {
      await act(async () => root.render(<Marketplace searchQuery="" userId={79} request={request} />))
      await click('Giỏ')
      await click('Lưu yêu cầu đặt hàng (chưa thanh toán)')
      await click('Kiểm tra đơn hàng') // reloads the now empty cart
      expect(keys).toHaveLength(1)
      await click('Gửi lại để xác nhận')
      expect(keys).toEqual([keys[0], keys[0]])
      expect(signatures).toEqual([`${product.id}:1`, `${product.id}:1`])
      expect(host.textContent).toContain('Đã lưu yêu cầu #82')
      expect(host.textContent).not.toContain('đang chờ xác nhận')
      expect(window.sessionStorage.getItem('chatnet.checkout-intent.v1:79:2')).toBeNull()
    } finally {
      window.sessionStorage.removeItem('chatnet.checkout-intent.v1:79:2')
    }
  })

  it.each([true, false])('resends the original signature and settles only a confirmed rejection (confirmed=%s)', async confirmed => {
    const sent: string[] = []
    let items = [{ ...product, quantity: 1 }]
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        const body = JSON.parse(String(init.body)) as { cartSignature: string }
        sent.push(body.cartSignature)
        if (sent.length === 1 || !confirmed) throw new TypeError('Request did not reach server')
        return Response.json({ error: 'cart changed' }, { status: 409 })
      }
      if (path.startsWith('/api/marketplace/cart')) return Response.json({ items })
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const click = async (label: string) => {
      const button = [...host.querySelectorAll<HTMLButtonElement>('button')].find(b => b.textContent?.includes(label))
      expect(button, label).toBeDefined()
      await act(async () => button?.click())
    }
    try {
      await act(async () => root.render(<Marketplace searchQuery="" userId={96} request={request} />))
      await click('Giỏ')
      await click('Lưu yêu cầu đặt hàng (chưa thanh toán)')
      items = [{ ...product, quantity: 2 }]
      await click('Kiểm tra đơn hàng')
      await click('Gửi lại để xác nhận')
      expect(sent).toEqual([product.id + ':1', product.id + ':1'])
      const alert = host.querySelector('[role="alert"]')?.textContent
      const journal = window.localStorage.getItem('chatnet:mutation-queue:v1:96')
      if (confirmed) {
        expect(alert).toContain('Đơn bị từ chối')
        expect(journal).toBeNull()
        expect(window.sessionStorage.getItem('chatnet.checkout-intent.v1:96:2')).toBeNull()
      } else {
        expect(alert).toContain('Chưa xác nhận được yêu cầu đặt hàng')
        expect(journal).toContain('"fingerprint":"' + product.id + ':1"')
      }
    } finally {
      window.localStorage.removeItem('chatnet:mutation-queue:v1:96')
      window.sessionStorage.removeItem('chatnet.checkout-intent.v1:96:2')
    }
  })

  it.each(['localStorage', 'sessionStorage'] as const)('queues checkout in %s and explicitly resumes the same key after account switching', async (storeName) => {
    let online = false
    const network = vi.spyOn(window.navigator, 'onLine', 'get').mockImplementation(() => online)
    const sent: string[] = []
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        const payload = JSON.parse(String(init.body)) as { sellerId: number; idempotencyKey: string }
        sent.push(payload.idempotencyKey)
        return Response.json({ id: 5001 })
      }
      if (path === '/api/marketplace/cart?limit=200&versioned=1') return Response.json({ items: [{ ...product, quantity: 1 }] })
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const intentKey = 'chatnet.checkout-intent.v1:89:2'
    const journalKey = 'chatnet:mutation-queue:v1:89'
    const localStore = window.localStorage
    const sessionStore = window.sessionStorage
    const journalStore = storeName === 'localStorage' ? localStore : sessionStore
    const unusedStore = storeName === 'localStorage' ? sessionStore : localStore
    const blockedLocal = storeName === 'sessionStorage'
      ? vi.spyOn(window, 'localStorage', 'get').mockImplementation(() => { throw new Error('localStorage blocked') })
      : undefined
    const clickCheckout = async () => {
      const tab = [...host.querySelectorAll<HTMLButtonElement>('nav button')]
        .find(button => button.textContent?.includes('Giỏ'))
      await act(async () => tab?.click())
      const checkout = [...host.querySelectorAll<HTMLButtonElement>('button')]
        .find(button => button.textContent === 'Lưu yêu cầu đặt hàng (chưa thanh toán)')
      expect(checkout).toBeDefined()
      await act(async () => checkout?.click())
    }
    try {
      await act(async () => root.render(<Marketplace searchQuery="" userId={89} request={request} />))
      await clickCheckout()
      expect(sent).toEqual([])
      expect(host.querySelector('[role="alert"]')?.textContent).toContain('Yêu cầu được giữ lại')
      expect(host.textContent).toContain('Có 1 yêu cầu đặt hàng đang chờ xác nhận')
      const review = [...host.querySelectorAll<HTMLButtonElement>('button')]
        .find(button => button.textContent === 'Kiểm tra đơn hàng')
      expect(review).toBeDefined()
      await act(async () => review?.click())
      expect(sent).toEqual([]) // reviewing pending status is GET-only, NEVER auto checkout
      const pending = JSON.parse(journalStore.getItem(journalKey)!) as { idempotencyKey: string; state: string }[]
      expect(pending).toHaveLength(1)
      expect(pending[0].state).toBe('queued')
      expect(unusedStore.getItem(journalKey)).toBeNull()

      // A→B→A remount must never automatically submit the saved operation.
      await act(async () => root.render(<Marketplace searchQuery="" userId={90} request={request} />))
      await act(async () => root.render(<Marketplace searchQuery="" userId={89} request={request} />))
      expect(sent).toEqual([])
      online = true
      await clickCheckout()
      expect(sent).toEqual([pending[0].idempotencyKey])
      expect(journalStore.getItem(journalKey)).toBeNull()
      expect(window.sessionStorage.getItem(intentKey)).toBeNull()
      expect(host.textContent).not.toContain('Có 1 yêu cầu đặt hàng đang chờ xác nhận')
      expect(host.textContent).toContain('Đã lưu yêu cầu #5001')
    } finally {
      network.mockRestore()
      blockedLocal?.mockRestore()
      journalStore.removeItem(journalKey)
      sessionStore.removeItem(intentKey)
    }
  })

  it('recovers an unconfirmed checkout key from durable browser storage after sessionStorage is cleared', async () => {
    const journal = new Map<string, string>()
    const fakeLocalStorage = {
      getItem: (key: string) => journal.get(key) ?? null,
      setItem: (key: string, value: string) => { journal.set(key, value) },
      removeItem: (key: string) => { journal.delete(key) },
    }
    const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage')
    Object.defineProperty(window, 'localStorage', { configurable: true, value: fakeLocalStorage })
    let online = false
    const network = vi.spyOn(window.navigator, 'onLine', 'get').mockImplementation(() => online)
    const sent: string[] = []
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/orders' && init?.method === 'POST') {
        const body = JSON.parse(String(init.body)) as { idempotencyKey: string }
        sent.push(body.idempotencyKey)
        return Response.json({ id: 9001 })
      }
      if (path === '/api/marketplace/cart?limit=200&versioned=1') return Response.json({ items: [{ ...product, quantity: 1 }] })
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const cartButton = () => [...host.querySelectorAll<HTMLButtonElement>('nav button')]
      .find(button => button.textContent?.includes('Giỏ'))
    const checkoutButton = () => [...host.querySelectorAll<HTMLButtonElement>('button')]
      .find(button => button.textContent === 'Lưu yêu cầu đặt hàng (chưa thanh toán)')
    try {
      await act(async () => root.render(<Marketplace userId={97} searchQuery="" request={request} />))
      await act(async () => cartButton()?.click())
      await act(async () => checkoutButton()?.click())
      const stored = JSON.parse(journal.get('chatnet:mutation-queue:v1:97')!) as { idempotencyKey: string }[]
      expect(stored).toHaveLength(1)
      expect(sent).toEqual([])

      // A new tab has no session intent, but the durable account journal
      // retains the only safe key for this seller and cart.
      window.sessionStorage.removeItem('chatnet.checkout-intent.v1:97:2')
      await act(async () => root.render(<Marketplace userId={98} searchQuery="" request={request} />))
      await act(async () => root.render(<Marketplace userId={97} searchQuery="" request={request} />))
      expect(sent).toEqual([])
      online = true
      await act(async () => cartButton()?.click())
      await act(async () => checkoutButton()?.click())
      expect(sent).toEqual([stored[0].idempotencyKey])
      expect(journal.has('chatnet:mutation-queue:v1:97')).toBe(false)
      expect(host.textContent).toContain('Đã lưu yêu cầu #9001')
    } finally {
      network.mockRestore()
      window.sessionStorage.removeItem('chatnet.checkout-intent.v1:97:2')
      if (descriptor) Object.defineProperty(window, 'localStorage', descriptor)
      else Reflect.deleteProperty(window, 'localStorage')
    }
  })

  it('restores ONLY the public catalog after offline reload and replaces stale results on reconnect', async () => {
    const entries = new Map<string, string>()
    const storage = {
      getItem: (key: string) => entries.get(key) ?? null,
      setItem: (key: string, value: string) => { entries.set(key, value) },
      removeItem: (key: string) => { entries.delete(key) },
    }
    const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage')
    Object.defineProperty(window, 'localStorage', { configurable: true, value: storage })
    let available = true
    let updated = false
    const request = vi.fn(async (path: string) => {
      if (!available) throw new TypeError('network unavailable')
      const catalog = updated ? [{ ...product, title: 'Bàn học mới' }] : [product]
      return response(path, path.endsWith('/products') ? catalog : [])
    })
    try {
      await act(async () => root.render(<Marketplace searchQuery="" userId={777} request={request} />))
      expect(host.textContent).toContain('Bàn học')
      expect(entries.has('chatnet:marketplace-public-catalog:v1:777')).toBe(true)

      available = false
      await act(async () => root.render(<Marketplace searchQuery="" userId={778} request={request} />))
      expect(host.textContent).not.toContain('Bàn học')
      await act(async () => root.render(<Marketplace searchQuery="" userId={777} request={request} />))
      expect(host.textContent).toContain('Bàn học')
      expect(host.textContent).toContain('danh sách sản phẩm công khai đã lưu')
      expect(host.querySelector('[role="alert"]')?.textContent).toContain('network unavailable')
      expect(host.textContent).not.toContain('Đơn hàng của bạn') // private orders are not recovered

      available = true
      updated = true
      const before = request.mock.calls.length
      await act(async () => window.dispatchEvent(new Event('online')))
      expect(request.mock.calls.length).toBeGreaterThan(before)
      expect(host.textContent).toContain('Bàn học mới')
      expect(host.textContent).not.toContain('danh sách sản phẩm công khai đã lưu')
    } finally {
      if (descriptor) Object.defineProperty(window, 'localStorage', descriptor)
      else Reflect.deleteProperty(window, 'localStorage')
    }
  })

  it('reconciles a same-account cross-tab queue storage notification without replaying writes', async () => {
    const entries = new Map<string, string>()
    const storage = {
      getItem: (key: string) => entries.get(key) ?? null,
      setItem: (key: string, value: string) => { entries.set(key, value) },
      removeItem: (key: string) => { entries.delete(key) },
    }
    const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage')
    Object.defineProperty(window, 'localStorage', { configurable: true, value: storage })
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method && init.method !== 'GET') throw new Error('Unexpected mutation replay')
      return response(path, path.endsWith('/products') ? [product] : [])
    })
    const notify = (accountId: number) => {
      const event = new Event('storage')
      Object.defineProperty(event, 'key', { value: 'chatnet:mutation-queue:v1:' + accountId })
      window.dispatchEvent(event)
    }
    try {
      await act(async () => root.render(<Marketplace userId={765} searchQuery="" request={request} />))
      expect(host.textContent).not.toContain('Có 1 yêu cầu đặt hàng đang chờ xác nhận')
      // Simulate another tab saving an allowlisted checkout journal.
      storage.setItem('chatnet:mutation-queue:v1:765', JSON.stringify([{
        id: 'checkout_queued_765', accountId: 765, method: 'POST',
        path: '/api/marketplace/orders', sellerId: 2,
        fingerprint: '42:1', idempotencyKey: 'checkout_queued_765',
        state: 'unconfirmed', createdAt: 100, attempts: 1,
      }]))
      await act(async () => notify(766))
      expect(host.textContent).not.toContain('Có 1 yêu cầu đặt hàng đang chờ xác nhận')
      await act(async () => notify(765))
      expect(host.textContent).toContain('Có 1 yêu cầu đặt hàng đang chờ xác nhận')
      expect(request.mock.calls.every(([, init]) => !init || init.method === undefined || init.method === 'GET')).toBe(true)
    } finally {
      if (descriptor) Object.defineProperty(window, 'localStorage', descriptor)
      else Reflect.deleteProperty(window, 'localStorage')
    }
  })

  it('keeps the newer reconnect snapshot when a previous GET resolves out of order', async () => {
    let finish!: (response: Response) => void
    const oldCatalog = new Promise<Response>(resolve => { finish = resolve })
    let catalogReads = 0
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/marketplace/products') {
        catalogReads++
        if (catalogReads === 1) return oldCatalog
        return Response.json({ products: [{ ...product, title: 'Cập nhật mới' }] })
      }
      return response(path)
    })
    await act(async () => root.render(<Marketplace userId={651} searchQuery="" request={request} />))
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(catalogReads).toBe(2)
    expect(host.textContent).toContain('Cập nhật mới')
    await act(async () => finish(Response.json({ products: [{ ...product, title: 'Dữ liệu đã cũ' }] })))
    expect(host.textContent).toContain('Cập nhật mới')
    expect(host.textContent).not.toContain('Dữ liệu đã cũ')
    expect(request.mock.calls.every(([, init]) => !init?.method || init.method === 'GET')).toBe(true)
  })

})

describe('Marketplace confirmed checkout rejection', () => {
  it('clears both records, refreshes a changed cart, and sends a new key only on explicit retry', async () => {
    const entries = new Map<string, string>()
    const fakeLocalStorage = {
      getItem: (key: string) => entries.get(key) ?? null,
      setItem: (key: string, value: string) => { entries.set(key, value) },
      removeItem: (key: string) => { entries.delete(key) },
    }
    const descriptor = Object.getOwnPropertyDescriptor(window, 'localStorage')
    Object.defineProperty(window, 'localStorage', { configurable: true, value: fakeLocalStorage })
    const journalKey = 'chatnet:mutation-queue:v1:1917'
    const intentKey = 'chatnet.checkout-intent.v1:1917:2'
    window.sessionStorage.removeItem(intentKey)
    const keys: string[] = []
    let quantity = 1
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (init?.method === 'POST' && path === '/api/marketplace/orders') {
        keys.push(JSON.parse(String(init.body)).idempotencyKey)
        if (keys.length === 1) {
          quantity = 2
          return Response.json({ error: 'cart changed' }, { status: 409 })
        }
        return Response.json({ id: 91 }, { status: 201 })
      }
      if (path === '/api/marketplace/cart?limit=200&versioned=1')
        return Response.json({ items: [{ ...product, stock: 3, quantity }], nextCursor: null })
      return response(path)
    })
    try {
      await act(async () => root.render(<Marketplace userId={1917} searchQuery="" request={request} />))
      const cart = [...host.querySelectorAll<HTMLButtonElement>('nav button')].find(b => b.textContent?.includes('Giỏ'))
      await act(async () => cart?.click())
      const checkout = () => [...host.querySelectorAll<HTMLButtonElement>('button')]
        .find(b => b.textContent === 'Lưu yêu cầu đặt hàng (chưa thanh toán)')
      expect(checkout()?.disabled).toBe(false)
      await act(async () => checkout()?.click())
      expect(keys).toHaveLength(1)
      expect(entries.get(journalKey)).toBeUndefined()
      expect(window.sessionStorage.getItem(intentKey)).toBeNull()
      expect(host.querySelector('[role="alert"]')?.textContent).toContain('Đơn bị từ chối')
      expect(request.mock.calls.filter(([path]) => path === '/api/marketplace/cart?limit=200&versioned=1')).toHaveLength(2)
      await act(async () => checkout()?.click())
      expect(keys).toHaveLength(2)
      expect(keys[1]).not.toBe(keys[0])
      expect(host.textContent).toContain('Đã lưu yêu cầu #91')
    } finally {
      window.sessionStorage.removeItem(intentKey)
      if (descriptor) Object.defineProperty(window, 'localStorage', descriptor)
      else Reflect.deleteProperty(window, 'localStorage')
    }
  })
})
