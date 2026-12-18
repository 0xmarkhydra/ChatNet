import { composePostContent } from './postExtras'

export const POST_CONTENT_LIMIT = 5000

export function validatePostDraft({ caption, checkInOpen, checkInLocation, taggedUsernames, feelingId, rating = '', tip = '', trip = '', requirePlace = false, attachmentCount, topics }: {
  caption: string
  checkInOpen: boolean
  checkInLocation: string
  taggedUsernames: string[]
  feelingId: string
  rating?: string
  tip?: string
  trip?: string
  requirePlace?: boolean
  attachmentCount: number
  topics: string[] | null
}) {
  const location = checkInOpen ? checkInLocation.trim() : ''
  const content = composePostContent({ caption, location, taggedUsernames, feelingId, rating, tip, trip })
  const contentLength = Array.from(content).length
  return {
    location, content, contentLength,
    hasContent: Boolean(caption.trim() || location || attachmentCount || taggedUsernames.length || feelingId || rating || tip.trim() || trip.trim()),
    missingLocation: checkInOpen && !location,
    missingPlace: requirePlace && Boolean(rating || tip.trim()) && !location,
    overLimit: contentLength > POST_CONTENT_LIMIT,
    needsTopic: topics !== null && topics.length === 0,
    invalidTopics: topics !== null && (topics.length === 0 || topics.length > 5 || topics.some(topic => !topic.trim() || Array.from(topic).length > 80)),
  }
}
