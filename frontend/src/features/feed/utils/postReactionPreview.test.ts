import { expect, it } from 'vitest'
import { nextPostReactionPreview } from './postReactionPreview'

it('optimistically adds and removes the first reaction', () => {
  expect(nextPostReactionPreview({ liked: false }, '👍')).toBe(true)
  expect(nextPostReactionPreview({ liked: true, myReaction: '👍' }, '👍')).toBe(false)
  expect(nextPostReactionPreview({ liked: true, myReaction: '❤️' }, '❤️')).toBe(false)
})

it('preserves the like count when changing from one emoji to another', () => {
  expect(nextPostReactionPreview({ liked: true, myReaction: '👍' }, '❤️')).toBe(true)
  expect(nextPostReactionPreview({ liked: true, myReaction: '❤️' }, '👍')).toBe(true)
  expect(nextPostReactionPreview({ liked: true, myReaction: '😢' }, '😡')).toBe(true)
})
