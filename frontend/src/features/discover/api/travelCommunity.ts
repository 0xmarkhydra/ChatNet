import type { ApiRequest } from '@/shared/types/api'
import { requestPlaces, type Place } from '@/shared/api/places'
import type { PublicCommunity } from './explore'

export type HubKind = 'question' | 'event' | 'companion'
export type HubInput = {kind:HubKind; title:string; body:string; placeId:string; topicKey:string; startDate:string; endDate:string; capacity:number; published:boolean; tripId?:string}
export type HubEntry = Omit<HubInput,'tripId'> & {id:number; placeName:string; topic:string; owner:boolean; userId:number; username:string; cancelled:boolean; joined:''|'accepted'|'pending'; count:number}
export type HubReply = {id:number;userId:number;username:string;body:string;mine:boolean;helpful:boolean}
export type HubMember = {userId:number;username:string;accepted:boolean}
export type HubLocal = {userId:number;username:string;posts:number;examplePost:number}
export type HubTopic = {key:string;name:string}
export type HubTrip = {id:string;title:string;startDate:string;endDate:string}
export type HubGroup = PublicCommunity & {placeId?:string;placeName?:string;membership?:'member'|'pending'|''}
export type HubPage<T> = {items:T[];hasMore:boolean}
export type HubFilter = {kind:HubKind;place:string;topic:string;q:string;from:string;to:string;mine:boolean}
const base = '/api/feed/community'
const entry = (id:number) => base + '/entry/' + id
async function read<T>(request:ApiRequest,path:string,signal:AbortSignal):Promise<T> {
  const response = await request(path,{signal,cache:'no-store'})
  if (!response.ok) throw Error('Travel community request failed: ' + response.status)
  return await response.json() as T
}
async function write(request:ApiRequest,path:string,method:'PUT'|'POST'|'PATCH'|'DELETE',body?:unknown) {
  const response = await request(path,{method,...(body===undefined?{}:{headers:{'Content-Type':'application/json'},body:JSON.stringify(body)})})
  if (!response.ok) throw Error('Travel community request failed: ' + response.status)
  return response
}
async function page<T>(request:ApiRequest,path:string,signal:AbortSignal):Promise<HubPage<T>> {
  const result = await read<HubPage<T>>(request,path,signal)
  if (!Array.isArray(result?.items) || typeof result.hasMore!=='boolean') throw Error('Invalid community page')
  return result
}
export function hubEntries(request:ApiRequest,filter:HubFilter,before:number,signal:AbortSignal) {
  const params = new URLSearchParams({kind:filter.kind,place:filter.place,topic:filter.topic,q:filter.q,from:filter.from,to:filter.to})
  if (filter.mine) params.set('mine','1')
  if (before) params.set('before',String(before))
  return page<HubEntry>(request,base+'/entries?'+params,signal)
}
export function hubReplies(request:ApiRequest,id:number,before:number,signal:AbortSignal) {
  return page<HubReply>(request,entry(id)+'/answers'+(before?'?before='+before:''),signal)
}
export function hubMembers(request:ApiRequest,id:number,signal:AbortSignal) {
  return read<HubMember[]>(request,entry(id)+'/members',signal)
}
export function hubLocals(request:ApiRequest,place:string,before:number,signal:AbortSignal) {
  const params = new URLSearchParams({place,...(before?{before:String(before)}:{})})
  return page<HubLocal>(request,base+'/locals?'+params,signal)
}
export function hubLocalPreference(request:ApiRequest,signal:AbortSignal) {return read<{enabled:boolean}>(request,base+'/local-preference',signal)}
export function setHubLocalPreference(request:ApiRequest,enabled:boolean) {return write(request,base+'/local-preference','PUT',{enabled})}
export function hubCreate(request:ApiRequest,client:string,body:HubInput) {return write(request,base+'/entries/'+encodeURIComponent(client),'PUT',body)}
export function hubVisibility(request:ApiRequest,id:number,published:boolean) {return write(request,entry(id),'PATCH',{published})}
export function hubCancel(request:ApiRequest,id:number) {return write(request,entry(id),'DELETE')}
export function hubJoin(request:ApiRequest,id:number,on:boolean) {return write(request,entry(id)+'/join',on?'PUT':'DELETE')}
export function hubAccept(request:ApiRequest,id:number,user:number,on:boolean) {return write(request,entry(id)+'/members/'+user,on?'PUT':'DELETE')}
export function hubAnswer(request:ApiRequest,id:number,client:string,body:string) {return write(request,entry(id)+'/answers/'+encodeURIComponent(client),'PUT',{body})}
export function hubDeleteAnswer(request:ApiRequest,id:number,answer:number) {return write(request,entry(id)+'/answer/'+answer,'DELETE')}
export function hubHelpful(request:ApiRequest,id:number,answer:number,on:boolean) {return write(request,entry(id)+'/answer/'+answer+'/helpful',on?'PUT':'DELETE')}
export function hubReport(request:ApiRequest,type:'travel_entry'|'travel_reply',id:number,reason:string) {return write(request,'/api/feed/reports','POST',{targetType:type,targetId:id,reason})}
export function hubBlock(request:ApiRequest,user:number) {return write(request,'/api/users/'+user+'/block','POST')}
export function hubOptions(request:ApiRequest,signal:AbortSignal):Promise<[Place[],HubTopic[],HubTrip[]]> {
  return Promise.all([requestPlaces(request,'',signal),read<HubTopic[]>(request,'/api/feed/topics?suggest=1&limit=100',signal),read<HubTrip[]>(request,base+'/trips',signal)])
}
export function hubGroups(request:ApiRequest,q:string,place:string,before:number,signal:AbortSignal) {
  const params=new URLSearchParams({q,place,limit:'30',...(before?{before:String(before)}:{})})
  return read<HubGroup[]>(request,'/api/groups/public?'+params,signal)
}
export async function hubJoinGroup(request:ApiRequest,id:number) {
  return await (await write(request,'/api/groups/'+id+'/join','POST')).json() as {conversationId:number;status:'member'|'pending'}
}
export async function hubCreateGroup(request:ApiRequest,body:{name:string;description:string;topic:string;placeId:string;visibility:'public'|'private'}) {
  return await (await write(request,'/api/conversations/groups','POST',{...body,usernames:[],rules:''})).json() as {id:number}
}
export async function hubChat(request:ApiRequest,username:string){return await (await write(request,'/api/conversations/direct','POST',{username})).json() as {id:number}}
