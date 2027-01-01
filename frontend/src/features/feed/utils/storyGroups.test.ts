import { describe, expect, it } from 'vitest'
import type { Story } from '../types'
import { groupStories } from './storyGroups'
import type { StoryGroup } from './storyGroups'

const story = (id: number, author: string, createdAt: string): Story => ({
  id, author, authorDisplayName: author.toUpperCase(), createdAt, expiresAt: '2099-01-01T00:00:00Z', text: 'x', background: 'berry',
})

const time = (story: Story) => Date.parse(story.createdAt) || 0

/** One group per author. Own stories first, then unseen before seen, newest first. */
function legacyGroupStories(stories: Story[], seen: ReadonlySet<number>, username: string): StoryGroup[] {
  const byAuthor = new Map<string, Story[]>()
  for (const story of stories) {
    const list = byAuthor.get(story.author)
    if (list) list.push(story)
    else byAuthor.set(story.author, [story])
  }
  const groups = Array.from(byAuthor, ([author, items]): StoryGroup => {
    const ordered = items.sort((a, b) => time(a) - time(b))
    const firstUnseen = ordered.find(story => !seen.has(story.id))
    return {
      author,
      displayName: ordered[0].authorDisplayName || author,
      stories: ordered,
      latest: ordered[ordered.length - 1],
      hasUnseen: firstUnseen !== undefined,
      openId: (firstUnseen ?? ordered[0]).id,
      own: author === username,
    }
  })
  return groups.sort((a, b) =>
    Number(b.own) - Number(a.own) || Number(b.hasUnseen) - Number(a.hasUnseen) || time(b.latest) - time(a.latest))
}

describe('groupStories', () => {
  const stories = [
    story(1, 'an', '2026-11-24T08:00:00Z'),
    story(2, 'an', '2026-11-24T09:00:00Z'),
    story(3, 'binh', '2026-11-24T10:00:00Z'),
    story(4, 'me', '2026-11-24T07:00:00Z'),
    story(5, 'chi', '2026-11-24T06:00:00Z'),
  ]

  it('groups by author: own first, unseen before seen, newest first', () => {
    const groups = groupStories(stories, new Set([5]), 'me')
    expect(groups.map(group => group.author)).toEqual(['me', 'binh', 'an', 'chi'])
    expect(groups[0].own).toBe(true)
    expect(groups.find(group => group.author === 'chi')?.hasUnseen).toBe(false)
  })

  it('opens the oldest unseen story, or the oldest when everything is seen', () => {
    expect(groupStories(stories, new Set([1]), 'me').find(group => group.author === 'an')?.openId).toBe(2)
    expect(groupStories(stories, new Set([1, 2]), 'me').find(group => group.author === 'an')?.openId).toBe(1)
  })

  it('does not mutate input order and keeps equal-time stories in their original order', () => {
    const stories = [
      story(3, 'an', '2026-11-24T09:00:00Z'),
      { ...story(2, 'an', '2026-11-24T08:00:00Z'), authorDisplayName: 'First label' },
      { ...story(1, 'an', '2026-11-24T08:00:00Z'), authorDisplayName: 'Second label' },
    ]
    Object.freeze(stories)

    const [group] = groupStories(stories, new Set([2]), 'me')
    expect(stories.map(item => item.id)).toEqual([3, 2, 1])
    expect(group.stories.map(item => item.id)).toEqual([2, 1, 3])
    expect(group.openId).toBe(1)
    expect(group.latest.id).toBe(3)
    expect(group.displayName).toBe('First label')
  })

  it('uses the newest story as the preview', () => {
    const group = groupStories(stories, new Set(), 'me').find(item => item.author === 'an')
    expect(group?.latest.id).toBe(2)
    expect(group?.displayName).toBe('AN')
  })

  it('handles empty and singleton snapshots without changing metadata or references', () => {
    expect(groupStories([], new Set(), 'me')).toEqual([])
    const item = { ...story(10, 'me', 'invalid'), authorDisplayName: '' }
    const [group] = groupStories([item], new Set([10]), 'me')
    expect(group).toEqual({ author: 'me', displayName: 'me', stories: [item], latest: item, hasUnseen: false, openId: 10, own: true })
    expect(group.latest).toBe(item)
    expect(group.stories[0]).toBe(item)
  })

  it('preserves legacy invalid timestamp fallback, equal-time ordering and updated snapshots', () => {
    const rows = [
      story(11, 'an', 'invalid'),
      story(12, 'binh', '2026-11-24T08:00:00Z'),
      story(13, 'an', '2026-11-24T15:00:00+07:00'),
      story(14, 'chi', '2026-11-24T08:00:00Z'),
    ]
    for (const seen of [new Set<number>(), new Set([11, 13]), new Set(rows.map(item => item.id))]) {
      expect(groupStories(rows, seen, 'me')).toEqual(legacyGroupStories(rows, seen, 'me'))
    }
    const changed = rows.map(item => item.id === 11 ? { ...item, createdAt: '2026-11-25T00:00:00Z' } : item)
    expect(groupStories(changed, new Set(), 'me')).toEqual(legacyGroupStories(changed, new Set(), 'me'))
    expect(groupStories(changed, new Set(), 'me')[0].latest.id).toBe(11)
  })

  it('matches legacy grouping and exact row references for 10,000 stories', () => {
    const rows = Array.from({ length: 10000 }, (_, index) =>
      story(index + 1, 'author' + (index % 100), index % 23 === 0 ? 'invalid' :
        new Date(Date.UTC(2026, 11, 24) + ((index * 7919) % 50000) * 1000).toISOString()))
    Object.freeze(rows)
    const seen = new Set(rows.filter(item => item.id % 3 === 0).map(item => item.id))
    const expected = legacyGroupStories(rows, seen, 'author0')
    const actual = groupStories(rows, seen, 'author0')
    expect(actual).toEqual(expected)
    expect(actual.every((group, index) => group.latest === expected[index].latest
      && group.stories.every((item, j) => item === expected[index].stories[j]))).toBe(true)
  })
})
