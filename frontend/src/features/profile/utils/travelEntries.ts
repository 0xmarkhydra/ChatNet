import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'

// Memories are intentional check-ins, not automatic publishing-device GPS.
export function checkInEntries(posts: Post[], publicOnly = false) {
  return posts.flatMap(post => {
    if (post.repostKind || post.originalPost || post.communityId || !post.content || (publicOnly && post.visibility !== 'public')) return []
    const location = parsePostExtras(post.content).location
    if (!location) return []
    const pin = parseMapCheckIn(location)
    const media = (post.attachments ?? []).filter(a => (a.kind === 'image' || a.kind === 'video') && a.url?.trim())
    return [{ post, label: pin?.name || location, pin, media, date: post.createdAt }]
  })
}

export function splitPlaceLabel(label: string) {
  const [name, ...rest] = label.split(',')
  return { name: name.trim() || label, address: rest.join(',').trim() }
}

export function matches(value: string, query: string) {
  const clean = (s: string) =>
    s
      .normalize('NFD')
      .replace(/\p{Diacritic}/gu, '')
      .toLowerCase()
      .replaceAll('đ', 'd')
  return clean(value).includes(clean(query.trim()))
}
