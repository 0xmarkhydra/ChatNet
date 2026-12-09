import { composePostContent } from './postExtras'

export const POST_CONTENT_LIMIT = 5000

export function validatePostDraft({ caption, checkInOpen, checkInLocation, taggedUsernames, feelingId, attachmentCount, topics }: {
  caption: string
  checkInOpen: boolean
  checkInLocation: string
  taggedUsernames: string[]
  feelingId: string
  attachmentCount: number
  topics: string[] | null
}) {
  const location = checkInOpen ? checkInLocation.trim() : ''
  const content = composePostContent({ caption, location, taggedUsernames, feelingId })
  const contentLength = Array.from(content).length
  return {
    location, content, contentLength,
    hasContent: Boolean(caption.trim() || location || attachmentCount || taggedUsernames.length || feelingId),
    missingLocation: checkInOpen && !location,
    overLimit: contentLength > POST_CONTENT_LIMIT,
    needsTopic: topics !== null && topics.length === 0,
    invalidTopics: topics !== null && (topics.length === 0 || topics.length > 5 || topics.some(topic => !topic.trim() || Array.from(topic).length > 80)),
  }
}
