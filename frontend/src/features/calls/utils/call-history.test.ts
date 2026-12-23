import { describe, expect, it, vi } from 'vitest'
import type { CallHistoryEntry } from '../lib/calls'
import { callOutcome, createCallDateFormatter, formatDuration, latestCallDuration } from './call-history'

const entry = (changes: Partial<CallHistoryEntry>): CallHistoryEntry => ({
  createdBy: 7, joined: false, declined: false, ...changes,
} as CallHistoryEntry)

describe('callOutcome', () => {
  it('preserves missed and declined incoming call labels', () => {
    expect(callOutcome(entry({}), 8)).toBe('Gọi nhỡ')
    expect(callOutcome(entry({ declined: true }), 8)).toBe('Đã từ chối')
  })

  it('distinguishes outgoing from answered incoming calls', () => {
    expect(callOutcome(entry({ joined: true, startedAt: '2026-11-13T03:00:00Z' }), 7)).toBe('Đã gọi')
    expect(callOutcome(entry({ joined: true, startedAt: '2026-11-13T03:00:00Z' }), 8)).toBe('Đã nhận')
    expect(callOutcome(entry({}), 7)).toBe('Không kết nối')
  })
})

describe('call history durations', () => {
  const endedCall = entry({
    status: 'ended', joined: true,
    startedAt: '2026-11-13T03:00:00.150Z',
    endedAt: '2026-11-13T03:01:05.925Z',
  })

  it('floors fractional seconds in an answered, ended call', () => {
    expect(formatDuration(endedCall)).toBe('01:05')
  })

  it.each([
    ['unanswered', { joined: false }],
    ['missing end', { endedAt: undefined }],
    ['invalid timestamp', { endedAt: 'unknown' }],
    ['end before start', { endedAt: '2026-11-13T02:59:59Z' }],
  ] satisfies [string, Partial<CallHistoryEntry>][])('shows zero for an %s duration', (_description, changes) => {
    expect(formatDuration({ ...endedCall, ...changes })).toBe('00:00')
  })

  it('uses the newest row even when unanswered, and returns zero for an empty history', () => {
    const newest = { ...endedCall, joined: false }
    expect(latestCallDuration([newest, endedCall])).toBe('00:00')
    expect(latestCallDuration([endedCall, newest])).toBe('01:05')
    expect(latestCallDuration([])).toBe('00:00')
  })
})

describe('call history dates', () => {
  it('formats all rows and detail with one formatter per render and keeps the same date output', () => {
    const dates = ['2026-11-13T03:00:00Z', '2026-12-15T18:43:00Z']
    const expected = dates.map(value =>
      new Intl.DateTimeFormat('vi-VN', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }).format(new Date(value)))
    const DateTimeFormat = Intl.DateTimeFormat
    const constructor = vi.spyOn(Intl, 'DateTimeFormat').mockImplementation(
      function (...args: ConstructorParameters<typeof DateTimeFormat>) {
        return new DateTimeFormat(...args)
      },
    )
    try {
      const render = createCallDateFormatter()
      expect(constructor).not.toHaveBeenCalled()
      expect(dates.map(render)).toEqual(expected)
      expect(render(dates[1])).toBe(expected[1])
      expect(constructor).toHaveBeenCalledTimes(1)

      const nextRender = createCallDateFormatter()
      expect(nextRender(dates[0])).toBe(expected[0])
      expect(constructor).toHaveBeenCalledTimes(2)
      expect(() => nextRender('invalid')).toThrow(RangeError)
    } finally {
      constructor.mockRestore()
    }
  })
})
