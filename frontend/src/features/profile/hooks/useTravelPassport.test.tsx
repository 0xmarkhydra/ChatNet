// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import type { Post } from '../../feed'
import { travelCheckinRevision } from '../utils/travelCheckinRevision'
import { useTravelPassport, type TravelPassportState } from './useTravelPassport'

const checkin = { id: 1, author: 'alice', visibility: 'public', content: '📍 Hà Nội [map:21,105]\nCaption', createdAt: '2026-12-10T00:00:00Z' } as Post
const passport = (count: number, owner = true, visibility = 'details') => Response.json({
  isOwner: owner, visibility, geographyStatus: 'ready', catalogVersion: 'test',
  provincesVisited: count, provincesTotal: 34, countriesCount: count, tripsCount: 0,
  provinces: [], countries: [], trips: [], badges: [],
})

describe('travel passport check-in reconciliation', () => {
  it('tracks geography candidates, not captions, reactions, or post order', () => {
    const initial = travelCheckinRevision([checkin])
    expect(travelCheckinRevision([{ ...checkin, likes: 9, content: checkin.content.replace('Caption', 'New caption') }])).toBe(initial)
    expect(travelCheckinRevision([{ ...checkin, id: 2, visibility: 'private' }, checkin])).toBe(initial)
    expect(travelCheckinRevision([{ ...checkin, content: '📍 Hà Nội' }])).toBe(travelCheckinRevision([]))
    expect(travelCheckinRevision([{ ...checkin, content: '📍 Đà Nẵng [map:16,108]' }])).not.toBe(initial)
    expect(travelCheckinRevision([{ ...checkin, visibility: 'friends' }])).toBe(travelCheckinRevision([]))
    const gps = { ...checkin, id: 2, content: 'Photo', publishLocation: { latitude: 16, longitude: 108, accuracy: 20, capturedAt: checkin.createdAt } }
    expect(travelCheckinRevision([gps, checkin])).toBe(travelCheckinRevision([checkin, gps]))
    expect(travelCheckinRevision([{ ...gps, publishLocation: { ...gps.publishLocation, latitude: 17 } }])).not.toBe(travelCheckinRevision([gps]))
  })

  it('reconciles create/edit/delete and ignores late data after scope changes', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const pending: { signal?: AbortSignal | null; resolve: (response: Response) => void }[] = []
    const request = vi.fn((_path: string, init?: RequestInit) => new Promise<Response>(resolve => pending.push({ signal: init?.signal, resolve })))
    const root = createRoot(document.createElement('div'))
    let current!: TravelPassportState
    function Probe({ posts, sessionKey, username, owner, enabled }: { posts: Post[]; sessionKey: string; username: string; owner: boolean; enabled: boolean }) {
      current = useTravelPassport({ request, username, sessionKey, owner, enabled, revision: travelCheckinRevision(posts) })
      return null
    }
    const render = (posts: Post[], sessionKey = 'A', username = 'alice', owner = true, enabled = true) =>
      act(async () => root.render(<Probe {...{ posts, sessionKey, username, owner, enabled }} />))
    const deliver = (index: number, response: Response) => act(async () => pending[index].resolve(response))
    try {
      await render([])
      await deliver(0, passport(0))
      expect(current.data?.provincesVisited).toBe(0)
      await render([checkin])
      expect(current.data).toBeNull()
      expect(current.busy).toBe(true)
      await deliver(1, passport(1))
      expect(current.data?.provincesVisited).toBe(1)
      await render([{ ...checkin, likes: 10, content: checkin.content.replace('Caption', 'Other caption') }])
      expect(request).toHaveBeenCalledTimes(2)
      await render([{ ...checkin, content: '📍 Đà Nẵng [map:16,108]' }])
      await render([{ ...checkin, visibility: 'friends' }])
      expect(pending[2].signal?.aborted).toBe(true)
      await deliver(2, passport(99))
      expect(current.data).toBeNull()
      await deliver(3, passport(0))
      expect(current.data?.provincesVisited).toBe(0)
      await render([checkin])
      await deliver(4, passport(1))
      await render([])
      await deliver(5, passport(0))
      expect(current.data?.provincesVisited).toBe(0)
      await act(async () => current.retry())
      expect(current.data).toBeNull()
      await render([], 'B', 'bob', false)
      expect(pending[6].signal?.aborted).toBe(true)
      await deliver(6, passport(42))
      await deliver(7, passport(5, false, 'private'))
      expect(current.data?.provincesVisited).toBeNull()
      await render([], 'B', 'bob', false, false)
      expect(current.data).toBeNull()
      expect(current.busy).toBe(false)
    } finally {
      await act(async () => root.unmount())
      vi.unstubAllGlobals()
    }
  })

  it('uses only the same owner snapshot offline, invalidates on denial, and clears it on session change', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const online = vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(true)
    const request = vi.fn().mockImplementation(async () => passport(4))
    const root = createRoot(document.createElement('div'))
    let current!: TravelPassportState
    function Probe({ sessionKey, owner = true }: { sessionKey: string; owner?: boolean }) {
      current = useTravelPassport({ request, username: 'alice', sessionKey, owner, enabled: true })
      return null
    }
    const render = (sessionKey: string, owner = true) => act(async () => root.render(<Probe {...{ sessionKey, owner }} />))
    try {
      await render('A')
      expect(current.data?.provincesVisited).toBe(4)
      online.mockReturnValue(false)
      request.mockRejectedValue(new TypeError('network unavailable'))
      await act(async () => current.retry())
      expect(current.stale).toBe(true)
      expect(current.data?.provincesVisited).toBe(4)
      request.mockResolvedValue(new Response(null, { status: 403 }))
      await act(async () => current.retry())
      expect(current.data).toBeNull()
      expect(current.stale).toBe(false)
      request.mockRejectedValue(new TypeError('network unavailable'))
      await act(async () => current.retry())
      expect(current.data).toBeNull()
      request.mockImplementation(async () => passport(5))
      await act(async () => current.retry())
      expect(current.data?.provincesVisited).toBe(5)
      request.mockRejectedValue(new TypeError('network unavailable'))
      await render('B')
      expect(current.data).toBeNull()
      request.mockImplementation(async () => passport(2, false))
      await render('B', false)
      expect(current.data?.provincesVisited).toBe(2)
      request.mockRejectedValue(new TypeError('network unavailable'))
      await act(async () => current.retry())
      expect(current.data).toBeNull()
      expect(current.stale).toBe(false)
    } finally {
      await act(async () => root.unmount())
      online.mockRestore()
      vi.unstubAllGlobals()
    }
  })

  it('refreshes when the page becomes visible or the connection returns', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const visible = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
    const request = vi.fn(async () => passport(1))
    const root = createRoot(document.createElement('div'))
    function Probe() {
      useTravelPassport({ request, username: 'alice', sessionKey: 'A', owner: true, enabled: true })
      return null
    }
    try {
      await act(async () => root.render(<Probe />))
      expect(request).toHaveBeenCalledTimes(1)
      visible.mockReturnValue('hidden')
      await act(async () => document.dispatchEvent(new Event('visibilitychange')))
      expect(request).toHaveBeenCalledTimes(1)
      visible.mockReturnValue('visible')
      await act(async () => document.dispatchEvent(new Event('visibilitychange')))
      expect(request).toHaveBeenCalledTimes(2)
      await act(async () => window.dispatchEvent(new Event('online')))
      expect(request).toHaveBeenCalledTimes(3)
    } finally {
      await act(async () => root.unmount())
      visible.mockRestore()
      vi.unstubAllGlobals()
    }
  })
})
