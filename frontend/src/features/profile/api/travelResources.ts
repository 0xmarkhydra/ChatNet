import type { ProfileRequest } from './profile'
import { requestPlaces } from '@/shared/api/places'
import type { MediaAttachment, PresignedUpload } from '@/shared/utils/media'
import { TravelRequestError } from './travelPassport'

export type Collection = { id: string; title: string; shared: boolean }
export type TravelReference = { placeId: string | null; postId: number | null }
export type CollectionItem = TravelReference & { id: string; placeName?: string }
export type TripStage = CollectionItem & { day: string; note: string; photos?: MediaAttachment[]; version?: number }
export type JournalNote = {photos?: MediaAttachment[]; id:string; day:string; note:string; shared:boolean; updatedAt?:string}
export type TripMember = {username:string; accepted:boolean}
export type TripInvitation = {id:string; owner:string; title:string; accepted:boolean}
export type TravelPage<T> = { items: T[]; nextCursor: string | null }

const root = '/api/feed/travel'
export const collectionPath = (username: string) => root + '/passports/' + encodeURIComponent(username) + '/collections'
export const ownCollectionPath = (id: string) => root + '/me/collections/' + encodeURIComponent(id)
export const stagePath = (id: string) => root + '/me/trips/' + encodeURIComponent(id) + '/stages'
const object = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null
const isCollection = (v: unknown): v is Collection => object(v) && typeof v.id === 'string' && typeof v.title === 'string' && typeof v.shared === 'boolean'
const isItem = (v: unknown): v is CollectionItem => object(v) && typeof v.id === 'string' &&
  (v.placeId === null || typeof v.placeId === 'string') && (v.postId === null || Number.isSafeInteger(v.postId)) &&
  (v.placeName === undefined || typeof v.placeName === 'string')
const isStage = (v: unknown): v is TripStage => isItem(v) && 'day' in v && typeof v.day === 'string' && 'note' in v && typeof v.note === 'string'

async function checked(request: ProfileRequest, path: string, init: RequestInit) {
  const response = await request(path, { cache: 'no-store', ...init })
  if (!response.ok) throw new TravelRequestError(response.status)
  return response
}
async function page<T>(request: ProfileRequest, path: string, key: string, validate: (v: unknown) => v is T, signal: AbortSignal, after?: string, onPage?:(raw:Record<string,unknown>)=>void): Promise<TravelPage<T>> {
  const raw: unknown = await (await checked(request, path + (after ? '?after=' + encodeURIComponent(after) : ''), { signal })).json()
  if (!object(raw) || !(raw.nextCursor === null || typeof raw.nextCursor === 'string')) throw Error('Invalid travel page')
  const items = raw[key]
  if (!Array.isArray(items) || !items.every(validate)) throw Error('Invalid travel items')
  if(!signal.aborted)onPage?.(raw)
  return { items, nextCursor: raw.nextCursor }
}
export const readCollections = (request: ProfileRequest, username: string, signal: AbortSignal, after?: string) =>
  page(request, collectionPath(username), 'collections', isCollection, signal, after)
export const readCollectionItems = (request: ProfileRequest, username: string, id: string, signal: AbortSignal, after?: string) =>
  page(request, collectionPath(username) + '/' + encodeURIComponent(id) + '/items', 'items', isItem, signal, after)
export const readStages = (request: ProfileRequest, id: string, signal: AbortSignal, after?: string) =>
  page(request, stagePath(id), 'stages', isStage, signal, after)

export async function writeTravelResource(request: ProfileRequest, path: string, value: unknown | null, signal: AbortSignal) {
  await checked(request, path, value === null ? { method: 'DELETE', signal } : {
    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(value), signal,
  })
}
export async function readCollectionPost(request: ProfileRequest, id: number, signal: AbortSignal) {
  const raw: unknown = await (await checked(request, '/api/posts/' + id + '?comments=none', { signal })).json()
  if (!object(raw) || raw.id !== id || typeof raw.content !== 'string') throw Error('Invalid collection post')
  return { ...raw, id, content: raw.content }
}

export async function readTravelChoices(request: ProfileRequest, signal: AbortSignal, placesOnly=false) {
  const [places, response] = await Promise.all([
    requestPlaces(request, '', signal),
    placesOnly ? Promise.resolve(Response.json([])) : checked(request, '/api/posts?scope=saved&limit=50&comments=preview', { signal }),
  ])
  const raw: unknown = await response.json()
  if (!Array.isArray(raw)) throw Error('Invalid saved posts')
  const posts = raw.filter((v): v is { id: number; content: string } => object(v) && Number.isSafeInteger(v.id) && typeof v.content === 'string')
  return { places: [...places].sort((a, b) => Number(b.saved) - Number(a.saved)), posts }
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
