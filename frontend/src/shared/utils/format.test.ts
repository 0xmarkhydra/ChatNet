import { describe, expect, it } from 'vitest'
import { formatConversationTime } from './format'

describe('formatConversationTime', () => {
  const now = new Date(2026, 11, 2, 0, 5)
  it('uses local calendar dates and a seven-day cutoff', () => {
    expect(formatConversationTime('2026-12-02T00:01:00', 'vi', now)).toBe('00:01')
    expect(formatConversationTime('2026-12-01T23:59:00', 'vi', now)).toBe('Th 3')
    expect(formatConversationTime('2026-11-29T12:00:00', 'vi', now)).toBe('CN')
    expect(formatConversationTime('2026-11-26T12:00:00', 'vi', now)).toBe('Th 5')
    expect(formatConversationTime('2026-11-25T12:00:00', 'vi', now)).toBe('25 thg 11')
    expect(formatConversationTime('2025-10-21T12:00:00', 'vi', now)).toBe('21 thg 10, 2025')
  })
  it('uses compact localized dates and weekdays', () => {
    expect(formatConversationTime('2026-12-01T23:59:00', 'en', now)).toBe('Tue')
    expect(formatConversationTime('2026-10-21T12:00:00', 'en', now)).toBe('21 Oct')
    expect(formatConversationTime('2026-12-01T23:59:00', 'zh', now)).toBe('周二')
    expect(formatConversationTime('2026-12-01T23:59:00', 'ja', now)).toBe('火')
    expect(formatConversationTime('2026-12-01T23:59:00', 'ko', now)).toBe('화')
    expect(formatConversationTime('invalid', 'en', now)).toBe('')
  })
})
