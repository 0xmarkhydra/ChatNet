import type { ApiRequest } from '@/shared/types/api'
import type { MediaAttachment } from '@/shared/utils/media'
import type { PlaceLabel } from '@/shared/api/places'

export type PublicPost = {
  id:number; author:string; authorDisplayName?:string; content:string
  place?:PlaceLabel; topics?:string[]; createdAt?:string; attachments?:MediaAttachment[]
}
export type Companion = {id:number; username:string; displayName:string; destination:string; startDate:string; endDate:string}

async function page<T extends {id:number}>(request:ApiRequest, path:string, q:string, before:number, signal:AbortSignal, valid:(item:T)=>boolean) {
  const params = new URLSearchParams({q:q.trim().slice(0,100)})
  if (before) params.set('before',String(before))
  const response = await request(path + '?' + params, {signal,cache:'no-store'})
  if (!response.ok) throw Error('Discovery request failed')
  const {items,nextCursor} = await response.json()
  if (!Array.isArray(items) || (nextCursor !== null && (!Number.isSafeInteger(nextCursor) || nextCursor <= 0 || (before && nextCursor >= before)))) throw Error('Invalid page')
  return {items:(items as T[]).filter(item => item && Number.isSafeInteger(item.id) && item.id>0 && (!before || item.id<before) && valid(item)),next:nextCursor as number|null}
}

export function readGlobalPosts(request:ApiRequest,q:string,before:number,signal:AbortSignal) {
  return page<PublicPost & {visibility:string}>(request,'/api/feed/discover/posts',q,before,signal,p=>
    p.visibility==='public' && typeof p.author==='string' && typeof p.content==='string' &&
    (!p.attachments || Array.isArray(p.attachments)) && (!p.topics || Array.isArray(p.topics)))
}

export function readCompanions(request:ApiRequest,q:string,before:number,signal:AbortSignal) {
  return page<Companion>(request,'/api/feed/travel/companions',q,before,signal,p=>
    typeof p.username==='string' && typeof p.destination==='string' && typeof p.displayName==='string' &&
    Number.isFinite(Date.parse(p.startDate)) && Number.isFinite(Date.parse(p.endDate)))
}
