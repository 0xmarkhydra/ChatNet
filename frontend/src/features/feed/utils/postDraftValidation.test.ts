import { describe, expect, it } from 'vitest'
import { POST_CONTENT_LIMIT, validatePostDraft } from './postDraftValidation'

const draft = { caption: '', checkInOpen: false, checkInLocation: '', taggedUsernames: [], feelingId: '', attachmentCount: 0, topics: null }

describe('post draft validation shared by UI and submit', () => {
  it('accepts media-only posts and rejects empty or incomplete check-in drafts', () => {
    expect(validatePostDraft(draft).hasContent).toBe(false)
    expect(validatePostDraft({ ...draft, attachmentCount: 1 }).hasContent).toBe(true)
    const result = validatePostDraft({ ...draft, caption: 'hello', checkInOpen: true, checkInLocation: ' ' })
    expect(result.missingLocation).toBe(true)
    expect(result.hasContent).toBe(true)
  })
  it('counts Unicode and serialized metadata against the same limit', () => {
    const result = validatePostDraft({ ...draft, caption: '🌍'.repeat(POST_CONTENT_LIMIT) })
    expect(result.contentLength).toBe(POST_CONTENT_LIMIT)
    expect(result.overLimit).toBe(false)
    const withMetadata = validatePostDraft({ ...draft, caption: result.content, checkInOpen: true, checkInLocation: 'Hà Nội', taggedUsernames: ['friend'] })
    expect(withMetadata.content).toContain('📍 Hà Nội')
    expect(withMetadata.content).toContain('@friend')
    expect(withMetadata.overLimit).toBe(true)
    expect(validatePostDraft({ ...draft, checkInLocation: 'hidden' }).content).toBe('')
  })
  it('validates required topics, maximum count, whitespace and Unicode length', () => {
    expect(validatePostDraft({ ...draft, topics: [] }).needsTopic).toBe(true)
    for (const topics of [[], [' '], ['a'.repeat(81)], ['1','2','3','4','5','6']]) {
      expect(validatePostDraft({ ...draft, topics }).invalidTopics).toBe(true)
    }
    expect(validatePostDraft({ ...draft, topics: ['🌍'.repeat(80)] }).invalidTopics).toBe(false)
    expect(validatePostDraft(draft).invalidTopics).toBe(false)
  })
  it('requires a place for experience data only when requested', () => {
    expect(validatePostDraft({ ...draft, rating: '4.5', requirePlace: true }).missingPlace).toBe(true)
    expect(validatePostDraft({ ...draft, rating: '4.5' }).missingPlace).toBe(false)
    expect(validatePostDraft({ ...draft, caption: 'hi', requirePlace: true }).missingPlace).toBe(false)
    expect(validatePostDraft({ ...draft, tip: 'go early', checkInOpen: true, checkInLocation: 'Cafe Giang', requirePlace: true }).missingPlace).toBe(false)
  })
})
