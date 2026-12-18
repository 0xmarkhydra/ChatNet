import { POST_FEELINGS, feelingPostLine } from './feelings'
import { TRIP_LINE_LIMIT } from './postTrip'

export type PostExtras = {
  caption: string
  location: string
  taggedUsernames: string[]
  feelingId: string
  rating: string
  tip: string
  trip: string
}

export const EXPERIENCE_TIP_LIMIT = 300
const RATING = /^(?:[1-4](?:\.5)?|5)$/

const oneLine = (value: string, limit: number) => value.replace(/\s+/g, ' ').trim().slice(0, limit)

/**
 * Compatibility with posts already stored on the cloud API: extras are serialized
 * as readable lines at the beginning of content. This parser keeps them separate
 * from the caption so the UI can render actual profile/location actions.
 */
export function parsePostExtras(content: string): PostExtras {
  const lines = content.replace(/\r\n/g, '\n').split('\n')
  const parsed: PostExtras = { caption: '', location: '', taggedUsernames: [], feelingId: '', rating: '', tip: '', trip: '' }
  let index = 0
  while (index < lines.length) {
    const line = lines[index].trim()
    if (line.startsWith('📍 ') && !parsed.location) {
      parsed.location = line.slice('📍 '.length).trim()
    } else if (line.startsWith('👥 Cùng với ') && parsed.taggedUsernames.length === 0) {
      const usernames = line.slice('👥 Cùng với '.length)
        .split(',').map(value => value.trim()).filter(value => /^@[\p{L}\p{N}_.-]+$/u.test(value))
        .map(value => value.slice(1))
      if (!usernames.length) break
      parsed.taggedUsernames = usernames
    } else if (line.startsWith('⭐ ') && !parsed.rating && RATING.test(line.slice('⭐ '.length).replace(/\/5$/, ''))) {
      parsed.rating = line.slice('⭐ '.length).replace(/\/5$/, '')
    } else if (line.startsWith('💸 ')) {
      // Cost lines from earlier drafts are no longer shown, but must not leak into the caption.
    } else if (line.startsWith('🧳 ') && !parsed.trip) {
      parsed.trip = oneLine(line.slice('🧳 '.length), TRIP_LINE_LIMIT)
    } else if (line.startsWith('💡 ') && !parsed.tip) {
      parsed.tip = oneLine(line.slice('💡 '.length), EXPERIENCE_TIP_LIMIT)
    } else {
      const feeling = POST_FEELINGS.find(item => line === feelingPostLine(item.id))
      if (!feeling || parsed.feelingId) break
      parsed.feelingId = feeling.id
    }
    index++
  }
  parsed.caption = lines.slice(index).join('\n').trim()
  return parsed
}

export function composePostContent({ caption, location, taggedUsernames, feelingId, rating = '', tip = '', trip = '' }: Omit<PostExtras, 'rating' | 'tip' | 'trip'> & Partial<Pick<PostExtras, 'rating' | 'tip' | 'trip'>>): string {
  const experienceTip = oneLine(tip, EXPERIENCE_TIP_LIMIT)
  return [
    location.trim() ? `📍 ${location.trim()}` : '',
    taggedUsernames.length ? `👥 Cùng với ${taggedUsernames.map(user => `@${user}`).join(', ')}` : '',
    feelingPostLine(feelingId),
    oneLine(trip, TRIP_LINE_LIMIT) ? `🧳 ${oneLine(trip, TRIP_LINE_LIMIT)}` : '',
    RATING.test(rating) ? `⭐ ${rating}/5` : '',
    experienceTip ? `💡 ${experienceTip}` : '',
    caption.trim(),
  ].filter(Boolean).join('\n')
}
