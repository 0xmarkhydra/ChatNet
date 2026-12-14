import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'

// Memories are intentional check-ins, not automatic publishing-device GPS.
export function checkInEntries(posts: Post[]) {
  return posts.flatMap(post => {
    if (post.repostKind || post.communityId || !post.content) return []
    const location = parsePostExtras(post.content).location
    if (!location) return []
    const pin = parseMapCheckIn(location)
    const media = (post.attachments ?? []).filter(a => (a.kind === 'image' || a.kind === 'video') && a.url?.trim())
    return [{ post, label: pin?.name || location, pin, media, date: post.createdAt }]
  })
}
