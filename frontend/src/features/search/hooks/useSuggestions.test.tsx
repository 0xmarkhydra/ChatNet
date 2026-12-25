// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { Link, MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import type { ApiRequest } from '@/shared/types/api'
import { emptyHistory } from '../lib/searchHistory'
import { useSuggestions } from './useSuggestions'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
let root: ReturnType<typeof createRoot> | undefined
let host: HTMLDivElement

beforeEach(() => {
  vi.useFakeTimers()
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})

afterEach(async () => {
  await act(async () => root?.unmount())
  host.remove()
  vi.restoreAllMocks()
  vi.useRealTimers()
})

function Search({ request }: { request: ApiRequest }) {
  useSuggestions({ history: emptyHistory, request, sessionId: 'test',
    onQuery: () => {}, onPerson: () => {}, onCommunity: () => {} }, 'design', true)
  return <Link to="/other">Leave search</Link>
}

async function mount(request: ApiRequest) {
  await act(async () => root?.render(
    <MemoryRouter><Routes>
      <Route path="/" element={<Search request={request} />} />
      <Route path="/other" element={<p>Other page</p>} />
    </Routes></MemoryRouter>,
  ))
}

async function leave() {
  await act(async () => host.querySelector('a')?.click())
  expect(host.textContent).toBe('Other page')
}

it('cancels pending search timers when the route unmounts', async () => {
  const request = vi.fn(async () => ({ ok: true, json: async () => [] }) as Response)
  await mount(request)
  await leave()
  await act(async () => vi.advanceTimersByTime(500))
  expect(request).not.toHaveBeenCalled()
  expect(vi.getTimerCount()).toBe(0)
})

it('removes debounce listeners after requests start and aborts on route change', async () => {
  const remove = vi.spyOn(AbortSignal.prototype, 'removeEventListener')
  const request = vi.fn(async (_path: string, _init?: RequestInit) => ({ ok: true, json: async () => [] }) as Response)
  await mount(request)
  await act(async () => vi.advanceTimersByTimeAsync(250))
  expect(request).toHaveBeenCalledTimes(2)
  for (const [, init] of request.mock.calls) {
    expect(remove.mock.contexts).toContain(init?.signal)
    expect(init?.signal?.aborted).toBe(false)
  }
  await leave()
  for (const [, init] of request.mock.calls) expect(init?.signal?.aborted).toBe(true)
})
