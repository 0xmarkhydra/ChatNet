import { describe, expect, it } from 'vitest'
import { filterGroupConversations, filterOtherContactConversations } from './contactConversationRows'

describe('contact conversation rows', () => {
  it('keeps only matching groups in input order, folding Vietnamese case without stripping accents', () => {
    const first = { id: 4, name: 'NHÓM ĐÀ NẴNG', type: 'group' } as const
    const second = { id: 2, name: 'Đà Nẵng buổi tối', type: 'group' } as const
    const rows = [
      first,
      { id: 3, name: 'Đà Nẵng', type: 'direct' } as const,
      { id: 1, name: 'Da Nang', type: 'group' } as const,
      second,
    ]

    expect(filterGroupConversations(rows, 'đà nẵng')).toEqual([first, second])
    expect(filterGroupConversations(rows, '')).toEqual([first, rows[2], second])
  })

  it('excludes known friends by id or username but retains incomplete and duplicate rows in order', () => {
    const direct = (id: number, otherUserId?: number | null, otherUsername?: string | null) => ({
      id, name: 'HÀ NỘI', type: 'direct' as const, otherUserId, otherUsername,
    })
    const unknown = direct(9, null, null)
    const absent = direct(7)
    const falsy = direct(8, 0, '')
    const rows = [
      unknown, direct(2, 42, 'different'), direct(3, 99, 'tỪNG'),
      { id: 5, name: 'HÀ NỘI', type: 'group' as const },
      { ...direct(6, 77, 'unrelated'), name: 'Hà Nội khác' },
      { ...direct(1), name: 'Ha Noi' },
      absent, unknown, falsy,
    ]
    const friends = [
      { id: 42, username: 'separate' }, { id: 10, username: 'Từng' },
      { id: 10, username: 'Từng' }, { id: 0, username: '' },
    ]
    const result = filterOtherContactConversations(rows, friends, 'hà nội')

    expect(result).toEqual([unknown, rows[4], absent, unknown, falsy])
    expect(result[0]).toBe(unknown)
    expect(result[3]).toBe(unknown)
  })
})
