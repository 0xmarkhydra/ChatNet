// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { useCommunityPage } from './useCommunityPage'

type Item = { id: number; label?: string }
const response = (ids: number[]) => Response.json(ids.map(id => ({ id, label: String(id) })))

function mount(load: (before: number, signal: AbortSignal) => Promise<Response>) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.useFakeTimers()
  const root = createRoot(document.createElement('div'))
  let current!: ReturnType<typeof useCommunityPage<Item>> & { items: Item[]; setItems: (items: Item[]) => void }
  function Probe({ order }: { order: 'asc' | 'desc' }) {
    const [items, setItems] = useState<Item[]>([])
    current = { ...useCommunityPage(load, setItems, 3, 0, order), items, setItems }
    return null
  }
  return {
    get current() { return current },
    render: async (key = 'A', order: 'asc' | 'desc' = 'desc') => {
      await act(async () => root.render(<Probe key={key} order={order} />))
      await act(async () => { await vi.advanceTimersByTimeAsync(1) })
    },
    close: () => act(async () => root.unmount()),
  }
}

afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals() })

it.each([
  { order: 'desc' as const, head: [10, 9, 10], second: [9, 8, 8], third: [7, 7, 8], expected: [10, 9, 8, 7], cursors: [0, 10, 8] },
  { order: 'asc' as const, head: [1, 2, 1], second: [2, 3, 3], third: [4, 4, 3], expected: [1, 2, 3, 4], cursors: [0, 1, 3] },
])('deduplicates raw pages and stops a repeated tail in $order order', async fixture => {
  const calls: number[] = []
  const h = mount(async before => {
    calls.push(before)
    return response([fixture.head, fixture.second, fixture.third][calls.length - 1] ?? [])
  })
  try {
    await h.render('A', fixture.order)
    expect(h.current.items.map(item => item.id)).toEqual(fixture.expected.slice(0, 2))
    await act(async () => h.current.fetchPage())
    expect(h.current.status).toBe('more')
    await act(async () => h.current.fetchPage())
    expect(h.current.status).toBe('done')
    await act(async () => h.current.fetchPage())
    expect(h.current.items.map(item => item.id)).toEqual(fixture.expected)
    expect(calls).toEqual(fixture.cursors)
  } finally { await h.close() }
})

it.each([
  { order: 'desc' as const, head: [10, 9, 8], wrong: [7, 6, 9] },
  { order: 'asc' as const, head: [1, 2, 3], wrong: [4, 5, 2] },
])('stops a cursor that goes in the wrong direction ($order)', async fixture => {
  const calls: number[] = []
  const h = mount(async before => {
    calls.push(before)
    return response(before ? fixture.wrong : fixture.head)
  })
  try {
    await h.render('A', fixture.order)
    await act(async () => h.current.fetchPage())
    expect(h.current.status).toBe('done')
    await act(async () => h.current.fetchPage())
    expect(calls).toEqual([0, fixture.head.at(-1)])
  } finally { await h.close() }
})

it('keeps the accepted cursor after deletion, HTTP failure and invalid rows', async () => {
  const calls: number[] = []
  const h = mount(async before => {
    calls.push(before)
    if (!before) return response([10, 9, 8])
    if (calls.length === 2) return new Response(null, { status: 503 })
    if (calls.length === 3) return response([7, 0, 6])
    return response([7, 6])
  })
  try {
    await h.render()
    await act(async () => h.current.setItems([]))
    await act(async () => h.current.fetchPage())
    expect(h.current.status).toBe('error')
    await act(async () => h.current.fetchPage())
    expect(h.current.status).toBe('error')
    expect(h.current.items).toEqual([])
    await act(async () => h.current.fetchPage())
    expect(calls).toEqual([0, 8, 8, 8])
    expect(h.current.items.map(item => item.id)).toEqual([7, 6])
    expect(h.current.status).toBe('done')
  } finally { await h.close() }
})

it('does not refetch when the first page is short or empty', async () => {
  const calls: number[] = []
  const h = mount(async before => { calls.push(before); return response(calls.length === 1 ? [] : [1]) })
  try {
    await h.render()
    expect(h.current.status).toBe('done')
    await act(async () => h.current.fetchPage())
    expect(calls).toEqual([0])
  } finally { await h.close() }
})

it('cancels delayed old pages and resets the cursor when the keyed query changes', async () => {
  const calls: number[] = []
  let resolveOld: ((response: Response) => void) | undefined
  let oldSignal: AbortSignal | undefined
  const h = mount((before, signal) => {
    calls.push(before)
    if (before) { oldSignal = signal; return new Promise(resolve => { resolveOld = resolve }) }
    return Promise.resolve(response(calls.length === 1 ? [10, 9, 8] : [20]))
  })
  try {
    await h.render('A')
    await act(async () => { void h.current.fetchPage() })
    expect(h.current.status).toBe('loading')
    await h.render('B')
    expect(oldSignal?.aborted).toBe(true)
    await act(async () => { resolveOld?.(response([7])); await Promise.resolve() })
    expect(calls).toEqual([0, 8, 0])
    expect(h.current.items.map(item => item.id)).toEqual([20])
    expect(h.current.status).toBe('done')
  } finally { await h.close() }
})

it('continues a duplicate-only page when the raw cursor advances', async () => {
  const calls: number[] = []
  const h = mount(async before => {
    calls.push(before)
    return response(before === 10 ? [9, 9, 9] : before === 9 ? [8, 7] : [10, 9, 10])
  })
  try {
    await h.render()
    await act(async () => h.current.fetchPage())
    expect(h.current.items.map(item => item.id)).toEqual([10, 9])
    expect(h.current.status).toBe('more')
    await act(async () => h.current.fetchPage())
    expect(calls).toEqual([0, 10, 9])
    expect(h.current.items.map(item => item.id)).toEqual([10, 9, 8, 7])
    expect(h.current.status).toBe('done')
  } finally { await h.close() }
})
