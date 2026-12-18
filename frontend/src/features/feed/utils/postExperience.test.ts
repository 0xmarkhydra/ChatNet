import { describe, expect, it } from 'vitest'
import { composePostContent, parsePostExtras } from './postExtras'

const base = { caption: 'Đáng thử', location: '', taggedUsernames: [], feelingId: '' }

describe('experience extras', () => {
  it('round-trips rating and note before the caption', () => {
    const content = composePostContent({ ...base, rating: '4.5', tip: 'Đến trước 8 giờ' })
    expect(content).toBe('⭐ 4.5/5\n💡 Đến trước 8 giờ\nĐáng thử')
    expect(parsePostExtras(content)).toMatchObject({ rating: '4.5', tip: 'Đến trước 8 giờ', caption: 'Đáng thử' })
  })

  it('keeps the location line ahead of the experience lines', () => {
    const content = composePostContent({ ...base, location: 'Hà Nội', rating: '5', tip: 'Sớm' })
    expect(content.split('\n').slice(0, 3)).toEqual(['📍 Hà Nội', '⭐ 5/5', '💡 Sớm'])
    expect(parsePostExtras(content)).toMatchObject({ location: 'Hà Nội', rating: '5', tip: 'Sớm' })
  })

  it('drops invalid ratings and limits one-line values', () => {
    expect(composePostContent({ ...base, rating: '5.5' })).toBe('Đáng thử')
    expect(composePostContent({ ...base, rating: '0' })).toBe('Đáng thử')
    const content = composePostContent({ ...base, tip: 'x\ny'.repeat(200) })
    const parsed = parsePostExtras(content)
    expect(parsed.tip.length).toBeLessThanOrEqual(300)
    expect(parsed.tip).not.toContain('\n')
  })

  it('leaves ordinary posts alone and hides legacy cost lines', () => {
    expect(parsePostExtras('Chỉ có chữ')).toMatchObject({ rating: '', tip: '', caption: 'Chỉ có chữ' })
    expect(parsePostExtras('⭐ 4/5\n💸 ~45.000 ₫\nĐáng thử')).toMatchObject({ rating: '4', caption: 'Đáng thử' })
    expect(parsePostExtras('⭐ tuyệt vời\nmình thích')).toMatchObject({ rating: '', caption: '⭐ tuyệt vời\nmình thích' })
  })
})
