import { expect, it } from 'vitest'
import { applyCommentPreview } from './commentPreview'
import type { FeedComment } from '../types'
const item = (id: number, parentId?: number): FeedComment => ({ id, parentId, author: 'me', content: 'original', createdAt: '' })

it('hides the entire deleted subtree even with unordered replies', () => {
  const confirmed = [item(3, 2), item(4), item(2, 1), item(1)]
  expect(applyCommentPreview(confirmed, null, 1)).toEqual([confirmed[1]])
  expect(applyCommentPreview(confirmed, null, null)).toBe(confirmed)
})
it('rolls back edits against current confirmed fields, without altering the snapshot', () => {
  const confirmed = [{ ...item(1), likes: 5 }, item(2)]
  const preview = applyCommentPreview(confirmed, { id: 1, content: 'edited' }, null)
  expect(preview[0]).toMatchObject({ content: 'edited', likes: 5 })
  expect(preview[1]).toBe(confirmed[1])
  expect(confirmed[0].content).toBe('original')
})
