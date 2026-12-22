// Development-only preview. All travel reads use local fixtures; writes never reach a server.
import { useState } from 'react'
import { Link, useLocation, useSearchParams } from 'react-router-dom'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import TravelPassportPage from '../src/features/profile/components/TravelPassportPage'
import { fakePassport, fakeCatalog, fakeTrips, fakeCheckins } from './FakeAPI'
import type { Post } from '../src/features/feed'
import type { ProfileRequest } from '../src/features/profile/api/profile'
import bay from '../src/features/profile/components/travel-art-bay.webp'
import seoul from '../src/features/profile/components/travel-art-seoul.webp'
import japan from '../src/features/profile/components/travel-art-japan.webp'

const artwork = { bay, seoul, japan } as const
const samplePosts = fakeCheckins().filter(item=>item.scene in artwork).map((item,index)=>({
  id:index+1, visibility:'public', content:'📍 '+item.place+'\n'+item.caption,
  createdAt:item.date+'T00:00:00Z', attachments:[{kind:'image',url:artwork[item.scene as keyof typeof artwork]}]
} as Post))
const makeRequest = (empty:boolean):ProfileRequest => async (path,init) => {
  if(init?.method && init.method!=='GET')return new Response(null,{status:405})
  const url=new URL(path,'http://demo.invalid')
  if(url.pathname==='/api/feed/travel/catalog')return Response.json(fakeCatalog())
  if(/^\/api\/feed\/travel\/passports\/[^/]+\/trips$/.test(url.pathname))return Response.json(empty?{trips:[],nextCursor:null}:fakeTrips(url.searchParams.get('after')??undefined))
  if(/^\/api\/feed\/travel\/passports\/[^/]+$/.test(url.pathname)){
    const data=fakePassport(true)
    return Response.json(empty?{...data,provinces:[],countries:[],provincesVisited:0,countriesCount:0,trips:[],currentTrip:null,tripsCount:0,tripsThisMonth:0,badges:[]}:data)
  }
  return new Response(null,{status:404})
}
const fullRequest=makeRequest(false),emptyRequest=makeRequest(true)
export default function TravelPageDemo({username='demo'}:{username?:string}) {
 const [params,setParams]=useSearchParams()
 const location=useLocation()
 const empty=params.get('empty')==='1'
 const [memory,setMemory]=useState<Post|null>(null)
 const [checkInOpen,setCheckInOpen]=useState(false)
 const standalone=location.pathname.endsWith('.html')
 const real=new URLSearchParams(params);real.set('demo','0');real.delete('empty')
 return <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
   <div className="flex w-full max-w-none flex-wrap items-center justify-between gap-2 px-4 py-2 text-xs text-muted-foreground">
     <span className="font-medium">DEV · Dữ liệu mẫu · Không lưu lên máy chủ</span>
     <div className="flex flex-wrap items-center gap-3">
       <button type="button" className="cursor-pointer text-primary hover:underline" onClick={()=>setParams(old=>{const next=new URLSearchParams(old);if(empty)next.delete('empty');else next.set('empty','1');return next})}>{empty?'Xem dữ liệu đầy đủ':'Xem trạng thái trống'}</button>
       <Link className="text-primary hover:underline" to={{pathname:'/travel',search:standalone?'demo=0':real.toString()}}>API thật</Link>
     </div>
   </div>
   <TravelPassportPage key={String(empty)} request={empty?emptyRequest:fullRequest} username={username} sessionKey={'travel-fixture-'+String(empty)} posts={empty?[]:samplePosts} busy={false} error="" more={false} onRetry={()=>{}} onMore={()=>{}} onOpen={setMemory} onCheckIn={()=>setCheckInOpen(true)}/>
   <Dialog open={checkInOpen} onOpenChange={setCheckInOpen}><DialogContent><DialogTitle>Check-in demo</DialogTitle><p>DEV only. No check-in is saved.</p></DialogContent></Dialog>
   <Dialog open={memory!==null} onOpenChange={open=>{if(!open)setMemory(null)}}>{memory&&<DialogContent><DialogTitle>Dữ liệu kỷ niệm mẫu</DialogTitle><img src={memory.attachments?.[0]?.url} alt="" className="block max-h-[60dvh] w-full rounded-ui-md object-contain"/><p className="whitespace-pre-wrap text-ui-body">{memory.content}</p></DialogContent>}</Dialog>
 </div>
}