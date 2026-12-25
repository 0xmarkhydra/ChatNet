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

const time = (story: Story) => Date.parse(story.createdAt) || 0

/** One group per author. Own stories first, then unseen before seen, newest first. */
export function groupStories(stories: Story[], seen: ReadonlySet<number>, username: string): StoryGroup[] {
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
