import type { ApiRequest } from '../../../shared/types/api'
import { attachmentRequestBody, type MediaAttachment } from '../../../shared/utils/media'
import type { Story, TextStoryInput, StoryMusic } from '../types'

export function listStories(request: ApiRequest, init?: RequestInit) {
  return request('/api/stories?includeText=true', init)
}

/** Resolve only the requested active references, in bounded batches. Never fall back to stale or unverified previews. */
export async function readStoryReferences(request: ApiRequest, ids: readonly number[], signal: AbortSignal): Promise<Story[]> {
  const unique = [...new Set(ids.filter(id => Number.isSafeInteger(id) && id > 0))]
  const stories: Story[] = []
  for (let start = 0; start < unique.length; start += 50) {
    if (signal.aborted) throw new Error('Story reference request aborted')
    const batch = unique.slice(start, start + 50)
    const response = await request(`/api/stories/references?ids=${batch.join(',')}`, { signal, cache: 'no-store' })
    if (!response.ok) throw new Error('Story references unavailable')
    const data: unknown = await response.json()
    if (!Array.isArray(data)) throw new Error('Invalid story references')
    for (const item of data) if (item && batch.includes(item.id)) stories.push(item as Story)
  }
  return stories
}

export function submitStory(request: ApiRequest, input: TextStoryInput | { attachment: MediaAttachment; music?: StoryMusic }, idempotencyKey?: string) {
  return request('/api/stories', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(idempotencyKey !== undefined ? { 'Idempotency-Key': idempotencyKey } : {}) },
    body: JSON.stringify('attachment' in input ? { attachment: attachmentRequestBody(input.attachment), music: input.music } : input),
  })
}

/** The signed-in viewer's own reaction to someone else's story. */
export async function readStoryReaction(request: ApiRequest, storyId: number, signal: AbortSignal) {
  const response = await request(`/api/stories/${storyId}/like`, { signal, cache: 'no-store' })
  if (!response.ok) throw new Error('Không thể tải cảm xúc.')
  return await response.json() as { liked: boolean; emoji?: string }
}

export async function recordStoryView(request: ApiRequest, storyId: number) {
  const response = await request(`/api/stories/${storyId}/view`, { method: 'PUT' })
  if (!response.ok) throw new Error('Không thể ghi lượt xem.')
}

export type StoryViewerEntry = { id: number; username: string; displayName: string; emoji?: string; viewedAt?: string }
export type StoryViewsResult = { total: number; viewers: StoryViewerEntry[]; next?: number }

/** Owner only: everyone who viewed or reacted. */
export async function readStoryViews(request: ApiRequest, storyId: number, signal: AbortSignal, after?: number) {
  const response = await request(`/api/stories/${storyId}/views${after ? `?after=${after}` : ''}`, { signal, cache: 'no-store' })
  if (!response.ok) throw new Error('Không thể tải lượt xem.')
  return await response.json() as StoryViewsResult
}

/** An empty emoji removes the reaction. */
export async function changeStoryReaction(request: ApiRequest, storyId: number, emoji: string) {
  const response = await request(`/api/stories/${storyId}/like`, emoji
    ? { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ emoji }) }
    : { method: 'DELETE' })
  if (!response.ok) throw new Error('Không thể cập nhật cảm xúc.')
}

export type StoryHighlight = import('../types').Story & { title: string }

export async function readStoryHighlights(request: ApiRequest, username: string, signal: AbortSignal) {
  const response = await request(`/api/stories/highlights?username=${encodeURIComponent(username)}`, { signal, cache: 'no-store' })
  if (!response.ok) throw new Error('Không tải được Tin nổi bật.')
  return await response.json() as StoryHighlight[]
}

export async function changeStoryHighlight(request: ApiRequest, storyId: number, title?: string) {
  const response = await request(`/api/stories/${storyId}/highlight`, title === undefined
    ? { method: 'DELETE' }
    : { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ title }) })
  if (response.status === 409) throw new Error('Bộ sưu tập đã đầy. Hãy gỡ một tin trước khi thêm tin mới.')
  if (response.status === 404) throw new Error('Tin đã hết hạn, bị xóa hoặc không còn thuộc về bạn.')
  if (!response.ok) throw new Error('Không thể cập nhật Tin nổi bật.')
}