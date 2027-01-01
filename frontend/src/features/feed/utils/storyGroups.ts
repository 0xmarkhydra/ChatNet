import type { Story } from '../types'

export type StoryGroup = {
  author: string
  displayName: string
  stories: Story[]
  /** Newest story, used for the preview and the "time ago" line. */
  latest: Story
  hasUnseen: boolean
  /** The story to open first: the oldest unseen one, else the oldest. */
  openId: number
  own: boolean
}

function toStoryGroup(author: string, ordered: Story[], seen: ReadonlySet<number>, username: string): StoryGroup {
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
}

/** One group per author. Own stories first, then unseen before seen, newest first. */
export function groupStories(stories: Story[], seen: ReadonlySet<number>, username: string): StoryGroup[] {
  if (stories.length === 0) return []
  if (stories.length === 1) return [toStoryGroup(stories[0].author, [stories[0]], seen, username)]

  // Cache timestamps only for this accepted snapshot; never retain them across
  // renders or account changes. Both sort passes reuse the same parsed value.
  const times = new Map<string, number>()
  const time = (story: Story) => {
    const raw = story.createdAt
    const cached = times.get(raw)
    if (cached !== undefined) return cached
    const parsed = Date.parse(raw) || 0
    times.set(raw, parsed)
    return parsed
  }
  const byAuthor = new Map<string, Story[]>()
  for (const story of stories) {
    const list = byAuthor.get(story.author)
    if (list) list.push(story)
    else byAuthor.set(story.author, [story])
  }
  const groups = Array.from(byAuthor, ([author, items]) =>
    toStoryGroup(author, items.sort((a, b) => time(a) - time(b)), seen, username))
  return groups.sort((a, b) =>
    Number(b.own) - Number(a.own) || Number(b.hasUnseen) - Number(a.hasUnseen) || time(b.latest) - time(a.latest))
}
