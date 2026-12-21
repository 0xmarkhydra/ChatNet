import type { ApiRequest } from '@/shared/types/api'
import type { MediaAttachment } from '@/shared/utils/media'

export type PlaceMedia = MediaAttachment & { id:number; url:string; author:string; postId:number }
export async function readPlaceMedia(request: ApiRequest, place: string, before: number, signal: AbortSignal) {
  const response = await request('/api/feed/places/' + encodeURIComponent(place) + '/media' + (before ? '?before=' + before : ''), { signal, cache:'no-store' })
  if (!response.ok) throw Error('Place media unavailable')
  const {items, nextCursor} = await response.json()
  if (!Array.isArray(items) || (nextCursor !== null && (!Number.isSafeInteger(nextCursor) || nextCursor <= 0 || (before && nextCursor >= before)))) throw Error('Invalid media page')
  const media: PlaceMedia[] = items.filter(item => item && Number.isSafeInteger(item.id) && item.id > 0 &&
    Number.isSafeInteger(item.postId) && item.postId > 0 && typeof item.author === 'string' &&
    typeof item.url === 'string' && /^https?:\/\//i.test(item.url) && (item.kind === 'image' || item.kind === 'video'))
    .map(item => ({...item, name:item.author, contentType:'', storageRef:'', sizeBytes:0}))
  return { media, next:nextCursor as number | null }
}
