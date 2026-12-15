import type { Post } from '../../feed'

/** Signature of loaded evidence candidates, not a client-side geographic aggregate.
 * The backend remains authoritative, including validation and scan limits.
 */
export function travelCheckinRevision(posts: readonly Post[]): string {
  const evidence = posts.flatMap(post => {
    if (post.visibility !== 'public' || post.communityId || post.repostKind || post.originalPost) return []
    const firstLine = (post.content ?? '').split('\n', 1)[0]
    const pin = firstLine.startsWith('📍 ') && firstLine.includes(' [map:') ? firstLine : null
    const gps = post.publishLocation
    if (!pin && !gps) return []
    return [{ id: post.id, createdAt: post.createdAt, pin, gps: gps ? [gps.latitude, gps.longitude, gps.accuracy, gps.capturedAt] : null }]
  })
  return JSON.stringify(evidence.sort((a, b) => a.id - b.id))
}
