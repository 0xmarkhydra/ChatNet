import { expect, it } from 'vitest'
import type { Post } from '../../feed'
import { checkInEntries, projectTravelCheckIns } from './travelEntries'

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

const image = (url: string) => ({ kind: 'image' as const, url, storageRef: 'test', name: 'photo.jpg', sizeBytes: 10, contentType: 'image/jpeg' })

it('shares parsed check-ins while keeping source order and latest footprint order independent', () => {
  const old = { ...post, id: 10, content: '📍 Hà Nội', createdAt: '2026-01-01T00:00:00Z', attachments: [image('/old.jpg')] }
  const other = { ...post, id: 11, content: '📍 Huế', createdAt: '2026-01-03T00:00:00Z' }
  const latest = { ...post, id: 12, content: '📍 HÀ  NỘI', createdAt: '2026-01-04T00:00:00Z', attachments: [image('/new.jpg')] }
  const duplicate = { ...old, content: '📍 Other place', createdAt: '2025-01-01T00:00:00Z' }
  const input = [old, other, duplicate, latest, post]
  input.forEach(Object.freeze)
  Object.freeze(input)
  const { entries, footprints } = projectTravelCheckIns(input)
  expect(entries.map(entry => entry.post)).toEqual([old, other, duplicate, latest])
  expect(entries[0].post).toBe(old)
  expect(footprints.map(({ id, count, url }) => [id, count, url])).toEqual([
    ['hà nội', 2, '/new.jpg'], ['huế', 1, undefined],
  ])
  expect(footprints[0].posts[0]).toBe(latest)
  expect(footprints[0].posts[1]).toBe(old)
  expect(input).toEqual([old, other, duplicate, latest, post])
})

it('keeps stable timestamp ties and selects the first available image without changing entries', () => {
  const first = { ...post, id: 20, content: '📍 Hanoi', attachments: [] }
  const second = { ...post, id: 21, content: '📍 HANOI', attachments: [image('/second.jpg')] }
  const third = { ...post, id: 22, content: '📍 Hanoi', attachments: [image('/third.jpg')] }
  const { entries, footprints } = projectTravelCheckIns([first, second, third])
  expect(footprints).toEqual([{ id: 'hanoi', label: 'Hanoi', count: 3, url: '/second.jpg', posts: [first, second, third] }])
  expect(entries.map(entry => entry.post)).toEqual([first, second, third])
})

it('returns empty projections for posts without intentional original check-ins', () => {
  const checkin = { ...post, content: '📍 Hanoi' }
  const input = [post, { ...checkin, id: 30, originalPost: checkin }, { ...checkin, id: 31, communityId: 1 }]
  expect(projectTravelCheckIns(input)).toEqual({ entries: [], footprints: [] })
})
