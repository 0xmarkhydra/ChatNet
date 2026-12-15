import { expect, it } from 'vitest'
import { restoreStoryAfterFailedDelete } from './storyMutation'
import type { Story } from '../types'

const story = (id: number, createdAt: string): Story => ({
  id, author: 'alice', createdAt, expiresAt: '2027-01-01T00:00:00Z',
  text: 'hello', background: 'berry',
})

it('restores a failed deletion without losing newer stories or changing their order', () => {
  const first = story(1, '2026-11-01T00:00:00Z')
  const deleted = story(2, '2026-11-02T00:00:00Z')
  const newest = story(3, '2026-11-03T00:00:00Z')
  const current = [newest, first]
  expect(restoreStoryAfterFailedDelete(current, deleted)).toEqual([newest, deleted, first])
  expect(current).toEqual([newest, first])
})

it('does not duplicate a story already restored by another reconciliation', () => {
  const deleted = story(2, '2026-11-02T00:00:00Z')
  const current = [deleted]
  expect(restoreStoryAfterFailedDelete(current, deleted)).toBe(current)
})
