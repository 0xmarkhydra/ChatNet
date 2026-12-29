/** Picks the "magazine" spotlight for the desktop feed: one cover story with a photo and up to three more reads.
 * Only posts already in the feed are used, so nothing new is fetched and nothing is hidden from the list. */
import type { Post } from '../types'

export type SpotlightItem = { post: Post; image?: string; headline: string; kicker?: string }
export type FeedSpotlight = { cover: SpotlightItem; reads: SpotlightItem[] }

const HOUR = 3_600_000

export function postImage(post: Post): string | undefined {
  return post.attachments?.find(item => item.kind === 'image' && item.url)?.url
}

/** First sentence (or the start) of the post, short enough to set as a headline. */
export function headline(content: string, max = 90): string {
  const text = content.replace(/\s+/g, ' ').trim()
  const sentence = /^(.+?[.!?…])(\s|$)/.exec(text)?.[1] ?? text
  if (Array.from(sentence).length <= max) return sentence
  const cut = Array.from(sentence).slice(0, max).join('')
  return cut.slice(0, Math.max(cut.lastIndexOf(' '), max * 0.6)).trimEnd() + '…'
}

/** The body under the headline, without repeating the sentence already used as the headline. */
export function spotlightExcerpt(item: SpotlightItem): string {
  const text = item.post.content.replace(/\s+/g, ' ').trim()
  if (item.headline.endsWith('…') || !text.startsWith(item.headline)) return text
  return text.slice(item.headline.length).trim()
}

function score(post: Post, now: number) {
  const ageHours = Math.max(0, (now - Date.parse(post.createdAt)) / HOUR) || 0
  const engagement = post.likes + 2 * (post.commentCount ?? post.comments.length) + 3 * (post.repostCount ?? 0)
  // Recent posts lead; engagement keeps a popular post on top for about a day.
  return (engagement + 4) / Math.pow(ageHours + 2, 0.8)
}

function item(post: Post): SpotlightItem {
  return { post, image: postImage(post), headline: headline(post.content), kicker: post.place?.name || post.communityName || post.topic }
}

export function feedSpotlight(posts: Post[], now: number = Date.now()): FeedSpotlight | null {
  const candidates = posts
    .filter(post => post.repostKind !== 'quick' && post.visibility !== 'private' && post.content.trim().length >= 12)
    .map(post => ({ post, value: score(post, now) }))
    .sort((a, b) => b.value - a.value)
  const coverIndex = candidates.findIndex(({ post }) => postImage(post))
  if (coverIndex < 0) return null
  const cover = item(candidates[coverIndex].post)
  const rest = candidates.filter((_, index) => index !== coverIndex).map(({ post }) => item(post))
  // Prefer reads with a photo, but keep text posts when there are not enough.
  const reads = [...rest.filter(read => read.image), ...rest.filter(read => !read.image)].slice(0, 3)
  return reads.length >= 2 ? { cover, reads } : null
}
