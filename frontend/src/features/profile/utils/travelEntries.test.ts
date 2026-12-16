import { expect, it } from 'vitest'
import type { Post } from '../../feed'
import { checkInEntries } from './travelEntries'

const post: Post = { id: 1, author: 'alice', visibility: 'public', content: 'Hello', likes: 0, liked: false, comments: [], createdAt: '2026-01-01T00:00:00Z' }

it('keeps intentional memories and does not treat automatic GPS as a check-in', () => {
  const gps = { ...post, publishLocation: { latitude: 21, longitude: 105, accuracy: 30, capturedAt: post.createdAt } }
  const checkin: Post = { ...post, id: 2, content: '📍 Hanoi [map:21.000000,105.000000]\nHello', attachments: [{ kind: 'image', url: 'https://example.test/a.jpg', storageRef: 'test', name: 'a.jpg', sizeBytes: 10, contentType: 'image/jpeg' }] }
  expect(checkInEntries([gps, checkin]).map(v => v.post.id)).toEqual([2])
  expect(checkInEntries([checkin])[0].label).toBe('Hanoi')
})

it('limits visitor memories to original public check-ins', () => {
  const original = { ...post, content: '📍 Hanoi [map:21,105]' }
  const posts = [original, { ...original, id: 2, visibility: 'friends' }, { ...original, id: 3, visibility: 'private' }, { ...original, id: 4, visibility: undefined }, { ...original, id: 5, repostKind: 'quote' }, { ...original, id: 6, originalPost: original }, { ...original, id: 7, communityId: 2 }] as Post[]
  expect(checkInEntries(posts, true).map(v => v.post.id)).toEqual([1])
  expect(checkInEntries(posts).map(v => v.post.id)).toEqual([1, 2, 3, 4])
})