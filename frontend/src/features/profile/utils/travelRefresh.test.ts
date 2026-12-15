// @vitest-environment jsdom
import { expect, it, vi } from 'vitest'
import { announceTravelChange, subscribeTravelRefresh } from './travelRefresh'

it('refreshes matching tabs without transmitting travel data and releases listeners', () => {
  const channels = new Set<Channel>()
  const sent: unknown[] = []
  class Channel {
    onmessage: ((event: { data: unknown }) => void) | null = null
    constructor(_name: string) { channels.add(this) }
    postMessage(data: unknown) {
      sent.push(data)
      for (const channel of channels) if (channel !== this) channel.onmessage?.({ data })
    }
    close() { channels.delete(this) }
  }
  vi.stubGlobal('BroadcastChannel', Channel)
  const visible = vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  const a = vi.fn(), b = vi.fn()
  const unsubA = subscribeTravelRefresh('alice', a)
  const unsubB = subscribeTravelRefresh('bob', b)
  try {
    announceTravelChange('alice')
    expect(sent).toEqual([{ username: 'alice' }])
    expect(a).toHaveBeenCalledOnce()
    expect(b).not.toHaveBeenCalled()
    visible.mockReturnValue('hidden')
    announceTravelChange('alice')
    expect(a).toHaveBeenCalledOnce()
    visible.mockReturnValue('visible')
    window.dispatchEvent(new Event('online'))
    expect(a).toHaveBeenCalledTimes(2)
    expect(b).toHaveBeenCalledOnce()
    unsubA()
    announceTravelChange('alice')
    expect(a).toHaveBeenCalledTimes(2)
  } finally {
    unsubA(); unsubB(); visible.mockRestore(); vi.unstubAllGlobals()
  }
  expect(channels.size).toBe(0)
})
