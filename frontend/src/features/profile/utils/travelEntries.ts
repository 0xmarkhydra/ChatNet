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

export type CheckInEntry = ReturnType<typeof checkInEntries>[number]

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

export type Footprint = { id: string; label: string; count: number; url?: string; posts: Post[] }

// One card per recorded location label, one visit per unique check-in post.
function groupFootprints(entries: readonly CheckInEntry[]): Footprint[] {
  const groups = new Map<string, Footprint>()
  const seen = new Set<number>()
  for (const entry of [...entries].sort((a, b) => b.date.localeCompare(a.date))) {
    if (seen.has(entry.post.id)) continue
    const label = entry.label.trim()
    if (!label) continue
    seen.add(entry.post.id)
    const id = label.normalize('NFC').toLowerCase().replace(/\s+/g, ' ')
    const group = groups.get(id) ?? { id, label, count: 0, posts: [] }
    group.count++
    group.posts.push(entry.post)
    group.url ??= entry.media.find(item => item.kind === 'image')?.url
    groups.set(id, group)
  }
  return [...groups.values()]
}

/** Derive both views from one set of parsed check-ins without reordering the source. */
export function projectTravelCheckIns(posts: Post[]) {
  const entries = checkInEntries(posts)
  return { entries, footprints: groupFootprints(entries) }
}
