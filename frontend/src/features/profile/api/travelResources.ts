import type { ProfileRequest } from './profile'
import { requestPlaces } from '@/shared/api/places'
import type { MediaAttachment, PresignedUpload } from '@/shared/utils/media'
import { checked, isItem, object, page, type CollectionItem } from '@/shared/api/travelCollections'

export {
  collectionPath, ownCollectionPath, readCollections, readCollectionItems, writeTravelResource,
  type Collection, type CollectionItem, type TravelReference, type TravelPage,
} from '@/shared/api/travelCollections'

export type TripStage = CollectionItem & { day: string; note: string; startsAt?: string | null; name?: string | null; photos?: MediaAttachment[]; version?: number }
export type JournalNote = {photos?: MediaAttachment[]; id:string; day:string; note:string; shared:boolean; updatedAt?:string}
export type TripMember = {username:string; accepted:boolean}
export type TripInvitation = {id:string; owner:string; title:string; accepted:boolean}

const root = '/api/feed/travel'
export const stagePath = (id: string) => root + '/me/trips/' + encodeURIComponent(id) + '/stages'
const isStage = (v: unknown): v is TripStage => isItem(v) && 'day' in v && typeof v.day === 'string' && 'note' in v && typeof v.note === 'string'

export const readStages = (request: ProfileRequest, id: string, signal: AbortSignal, after?: string) =>
  page(request, stagePath(id), 'stages', isStage, signal, after)

export async function readCollectionPost(request: ProfileRequest, id: number, signal: AbortSignal) {
  const raw: unknown = await (await checked(request, '/api/posts/' + id + '?comments=none', { signal })).json()
  if (!object(raw) || raw.id !== id || typeof raw.content !== 'string') throw Error('Invalid collection post')
  return { ...raw, id, content: raw.content }
}

export async function readTravelPlaces(request: ProfileRequest, query: string, signal: AbortSignal, savedOnly: boolean) {
  const places = await requestPlaces(request, query, signal, 80, savedOnly)
  return places.sort((a, b) => Number(!!b.saved) - Number(!!a.saved))
}

export async function readTravelSavedPosts(request: ProfileRequest, query: string, signal: AbortSignal, before?: string) {
  const limit = 50
  const params = new URLSearchParams({ scope: 'saved', limit: String(limit), comments: 'preview' })
  if (query) params.set('q', query)
  if (before) params.set('before', before)
  const raw: unknown = await (await checked(request, '/api/posts?' + params, { signal })).json()
  if (!Array.isArray(raw)) throw Error('Invalid saved posts')
  const items = raw.map((post: unknown) => {
    if (!object(post) || typeof post.id !== 'number' || !Number.isSafeInteger(post.id) || post.id < 1 || typeof post.content !== 'string') {
      throw Error('Invalid saved post')
    }
    return { ...post, id: post.id, content: post.content }
  })
  return { items, nextCursor: items.length === limit ? String(items[limit - 1].id) : null }
}
export const notePath = (id:string, version:string) => root + '/me/journal/' + encodeURIComponent(id) + '?' + new URLSearchParams({version})
export const readNotes = (request:ProfileRequest, username:string, signal:AbortSignal, after?:string,onSupport?:(photos:boolean)=>void) =>
  page(request, root+'/passports/'+encodeURIComponent(username)+'/journal', 'notes',
    (v:unknown):v is JournalNote => object(v)&&typeof v.id==='string'&&typeof v.day==='string'&&typeof v.note==='string'&&typeof v.shared==='boolean'&&
    (v.photos===undefined||(Array.isArray(v.photos)&&v.photos.length<=4&&v.photos.every(photo=>object(photo)&&photo.kind==='image'&&typeof photo.storageRef==='string'&&typeof photo.name==='string'&&typeof photo.contentType==='string'&&typeof photo.sizeBytes==='number'&&(photo.url===undefined||typeof photo.url==='string'))))&&(v.updatedAt===undefined||(typeof v.updatedAt==='string'&&Number.isFinite(Date.parse(v.updatedAt)))),signal,after,raw=>onSupport?.(raw.photoLimit===4))
export const tripRoot = (id:string) => root+'/me/trips/'+encodeURIComponent(id)
export const sharedStagePath = (owner:string,id:string) => root+'/shared/'+encodeURIComponent(owner)+'/'+encodeURIComponent(id)+'/stages'
export const invitationPath = (owner:string,id:string) => root+'/me/invitations/'+encodeURIComponent(owner)+'/'+encodeURIComponent(id)
export const readSharedStages = (request:ProfileRequest,owner:string,id:string,signal:AbortSignal,after?:string) =>
  page(request,sharedStagePath(owner,id),'stages',isStage,signal,after)
export async function readTravelArray<T>(request:ProfileRequest,path:string,signal:AbortSignal,validate:(v:unknown)=>v is T){
  const raw:unknown=await (await checked(request,path,{signal})).json()
  if(!Array.isArray(raw)||!raw.every(validate))throw Error('Invalid travel response')
  return raw
}
export const readMembers=(request:ProfileRequest,id:string,signal:AbortSignal)=>readTravelArray(request,tripRoot(id)+'/members',signal,(v):v is TripMember=>object(v)&&typeof v.username==='string'&&typeof v.accepted==='boolean')
export const readInvitations=(request:ProfileRequest,signal:AbortSignal)=>readTravelArray(request,root+'/me/invitations',signal,(v):v is TripInvitation=>object(v)&&typeof v.id==='string'&&typeof v.owner==='string'&&typeof v.title==='string'&&typeof v.accepted==='boolean')
export const readRecaps=(request:ProfileRequest,id:string,signal:AbortSignal)=>readTravelArray(request,tripRoot(id)+'/recaps',signal,(v):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>0)
export async function publishRecap(request:ProfileRequest,body:unknown,key:string,signal:AbortSignal){
  const result:unknown=await (await checked(request,'/api/posts',{method:'POST',headers:{'Content-Type':'application/json','Idempotency-Key':key},body:JSON.stringify(body),signal})).json()
  if(!object(result)||typeof result.id!=='number'||!Number.isSafeInteger(result.id))throw Error('Unconfirmed recap')
  return result.id
}
export async function uploadStagePhotos(request:ProfileRequest,files:File[]):Promise<MediaAttachment[]> {
  return uploadTravelFiles(request,files.slice(0,4),false,AbortSignal.timeout(120000))
}

export function uploadJournalPhotos(request:ProfileRequest,files:File[],signal:AbortSignal,cache:WeakMap<File,MediaAttachment>){
  if(files.length>4) throw Error('Too many journal photos')
  return uploadTravelFiles(request,files,false,signal,cache)
}

async function uploadTravelFiles(request:ProfileRequest,files:File[],videos:boolean,signal:AbortSignal,cache?:WeakMap<File,MediaAttachment>){
  const result:MediaAttachment[]=[]
  for(const file of files){
    const cached=cache?.get(file)
    if(cached){result.push(cached);continue}
    const kind=file.type.startsWith('image/')?'image':videos&&file.type.startsWith('video/')?'video':null
    if(!kind||!file.size) throw Error('Invalid travel file')
    const ticket=await (await checked(request,'/api/media/presign',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({scope:'feed',name:file.name,sizeBytes:file.size,contentType:file.type}),signal})).json() as PresignedUpload
    if(ticket.kind!==kind||!ticket.storageRef||!ticket.uploadUrl)throw Error('Invalid upload ticket')
    try{
      const response=await fetch(ticket.uploadUrl,{method:'PUT',body:file,headers:{'Content-Type':file.type},credentials:'omit',signal})
      if(!response.ok)throw Error('Upload rejected')
    }catch(err){
      if(!ticket.relayToken||signal.aborted)throw err
      await checked(request,'/api/media/relay?ref='+encodeURIComponent(ticket.storageRef),{method:'PUT',headers:{'Content-Type':file.type,'X-ChatNet-Relay-Token':ticket.relayToken},body:file,signal})
    }
    const media:MediaAttachment={storageRef:ticket.storageRef,name:file.name,sizeBytes:file.size,contentType:file.type,kind}
    cache?.set(file,media)
    result.push(media)
  }
  return result
}

const albumPath = root + '/me/memories'
export type ServerMemory = {
  id: string
  place: string
  createdAt: string
  media: MediaAttachment & {kind:'image'|'video';url:string}
}
export function readAlbum(request:ProfileRequest,signal:AbortSignal,after?:string) {
  return page(request,albumPath,'items',(v):v is ServerMemory => object(v) &&
    typeof v.id==='string' && typeof v.place==='string' && typeof v.createdAt==='string' && Number.isFinite(Date.parse(v.createdAt)) &&
    object(v.media) && (v.media.kind==='image'||v.media.kind==='video') && typeof v.media.name==='string' &&
    typeof v.media.url==='string' && !!v.media.url && typeof v.media.storageRef==='string' &&
    typeof v.media.contentType==='string' && typeof v.media.sizeBytes==='number',signal,after)
}
export async function saveAlbum(request:ProfileRequest,files:File[],place:string,cache:WeakMap<File,MediaAttachment>,signal:AbortSignal) {
  if(!files.length || files.length>12 || !place.trim() || place.trim().length>120)throw Error('Invalid album')
  const attachments=await uploadTravelFiles(request,files,true,signal,cache)
  await checked(request,albumPath,{method:'POST',headers:{'Content-Type':'application/json'},
    body:JSON.stringify({place:place.trim(),attachments}),signal})
}
export async function removeAlbumItem(request:ProfileRequest,id:string,signal:AbortSignal) {
  await checked(request,albumPath+'/'+encodeURIComponent(id),{method:'DELETE',signal})
}

export type PackingItem = { id: string; name: string; packed: boolean }
export type TripExpense = { id: string; name: string; amountMinor: number; currency: string; version: number }
const isPacking = (v: unknown): v is PackingItem => object(v) && typeof v.id === 'string' && typeof v.name === 'string' && typeof v.packed === 'boolean'
const isExpense = (v: unknown): v is TripExpense => object(v) && typeof v.id === 'string' && typeof v.name === 'string' && typeof v.amountMinor === 'number' && typeof v.currency === 'string' && typeof v.version === 'number'

export async function readPacking(request: ProfileRequest, id: string, signal: AbortSignal) {
  const raw: unknown = await (await checked(request, tripRoot(id) + '/packing', { signal })).json()
  if (!object(raw) || !Array.isArray(raw.items) || !raw.items.every(isPacking)) throw Error('Invalid travel response')
  return { items: raw.items, nextCursor: null }
}
export async function readExpenses(request: ProfileRequest, id: string, signal: AbortSignal, offset = '0') {
  const raw: unknown = await (await checked(request, tripRoot(id) + '/expenses?limit=100&offset=' + encodeURIComponent(offset), { signal })).json()
  if (!object(raw) || !Array.isArray(raw.items) || !raw.items.every(isExpense)) throw Error('Invalid travel response')
  return { items: raw.items, nextCursor: typeof raw.nextOffset === 'number' && raw.nextOffset > 0 ? String(raw.nextOffset) : null }
}
/** Splits the amount equally between the signed-in user and the members who accepted the trip. */
export async function addExpense(request: ProfileRequest, tripId: string, username: string, expense: { id: string; name: string; amountMinor: number; currency: string; day: string }, signal: AbortSignal) {
  const userId = async (name: string) => {
    const raw: unknown = await (await checked(request, '/api/users/' + encodeURIComponent(name) + '/profile', { signal })).json()
    if (!object(raw) || typeof raw.id !== 'number') throw Error('Invalid profile response')
    return raw.id
  }
  const members = (await readMembers(request, tripId, signal)).filter(member => member.accepted)
  const ids = await Promise.all([username, ...members.map(member => member.username)].map(userId))
  await checked(request, tripRoot(tripId) + '/expenses', { method: 'POST', headers: { 'Content-Type': 'application/json' }, signal,
    body: JSON.stringify({ ...expense, paidBy: ids[0], splitMethod: 'equal', participants: ids.map(id => ({ userId: id })) }) })
}
export const removeExpense = async (request: ProfileRequest, tripId: string, expense: TripExpense, signal: AbortSignal) => {
  await checked(request, tripRoot(tripId) + '/expenses/' + encodeURIComponent(expense.id) + '?version=' + expense.version, { method: 'DELETE', signal })
}
