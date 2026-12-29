// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import { createUiTranslator } from '@/shared/i18n/locale'
import { useTravelPassport } from '../hooks/useTravelPassport'
import { createTravelRecovery } from '../lib/travelRecovery'
import ProfileTravelManager from './ProfileTravelManager'
import { persistTripSetup, readTripSetup, type TripSetup } from './TripPlannerSetup'

it('keeps the trip editor mounted across a realtime passport refresh and completes remaining steps', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.useFakeTimers()
  vi.spyOn(document, 'visibilityState', 'get').mockReturnValue('visible')
  const records = new Map<string,string>()
  const storage = {getItem:(key:string)=>records.get(key)??null,setItem:(key:string,value:string)=>{records.set(key,value)},removeItem:(key:string)=>{records.delete(key)}}
  vi.stubGlobal('localStorage',storage)
  const descriptor=Object.getOwnPropertyDescriptor(navigator,'locks')
  Object.defineProperty(navigator,'locks',{configurable:true,value:{request:async (_:string,_opts:unknown,callback:(lock:object)=>Promise<unknown>)=>callback({})}})
  const session={sessionId:'trip-flow',token:'fixture',user:{id:42,username:'owner',displayName:'Owner',email:''}}
  const plan:TripSetup={trip:{id:'f80cf213-80a8-4fc0-979e-b791ccb96ef4',title:'Trip',destination:'Da Nang',startDate:'2026-12-20',endDate:'2026-12-21',shared:false,current:false,lookingForCompanion:false},confirmed:false,
    stages:[{id:'10000000-0000-4000-8000-000000000001',day:'2026-12-20',note:'Arrive',placeId:null,postId:null}],invitees:['friend']}
  const setupKey='sovo:travel:trip-plan:v1:42'
  persistTripSetup(setupKey,plan)
  const raw={isOwner:true,visibility:'details',geographyStatus:'ready',catalogVersion:'test'}
  let saved=false, finishStage:((response:Response)=>void)|undefined, finishRefresh:((response:Response)=>void)|undefined
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    if(init?.method==='PUT'){
      if(path.endsWith(plan.trip.id)){saved=true;return Response.json(plan.trip)}
      if(path.includes('/stages/'))return new Promise<Response>(resolve=>{finishStage=resolve})
      if(path.endsWith('/members/friend'))return new Response(null,{status:204})
      throw Error(path)
    }
    if(path.includes('/trips?'))return Response.json({trips:saved?[plan.trip]:[],nextCursor:null})
    if(saved && !finishRefresh)return new Promise<Response>(resolve=>{finishRefresh=resolve})
    return Response.json(raw)
  })
  const close=vi.fn(), host=document.createElement('div'), root=createRoot(host)
  document.body.append(host)
  function Probe(){
    const passport=useTravelPassport({request,username:'owner',sessionKey:session.sessionId,owner:true,enabled:true})
    if(!passport.data)return <div data-slot="passport-loading"/>
    return <ProfileTravelManager inline createOnOpen request={request} username="owner" sessionKey={session.sessionId} passport={passport} onFormClose={close}/>
  }
  try{
    await act(async()=>root.render(<SessionContext.Provider value={{session,sessionRef:{current:session}}}><Probe/></SessionContext.Provider>))
    const t=createUiTranslator('vi')
    const save=[...host.querySelectorAll('button')].find(b=>b.type==='submit'&&b.textContent===t('profile.tripCreate'))!
    expect(save).toBeDefined()
    expect(save.disabled).toBe(false)
    await act(async()=>save.click())
    expect(saved).toBe(true)
    expect(finishStage).toBeDefined()
    expect(close).not.toHaveBeenCalled()
    expect(readTripSetup(setupKey)?.confirmed).toBe(true)
    await act(async()=>{
      window.dispatchEvent(new CustomEvent('chatnet:travel-updated',{detail:{sessionId:session.sessionId,scope:'trips'}}))
      await vi.advanceTimersByTimeAsync(400)
    })
    expect(finishRefresh).toBeDefined()
    expect(host.querySelector('[data-slot="passport-loading"]')).toBeNull()
    await act(async()=>finishStage!(new Response(null,{status:204})))
    expect(request.mock.calls.filter(([path,init])=>init?.method==='PUT'&&path.endsWith('/members/friend'))).toHaveLength(1)
    expect(close).toHaveBeenCalledOnce()
    expect(readTripSetup(setupKey)).toBeNull()
    expect(createTravelRecovery(storage,42).read()).toBeNull()
    await act(async()=>finishRefresh!(Response.json(raw)))
  }finally{
    await act(async()=>root.unmount());host.remove()
    if(descriptor)Object.defineProperty(navigator,'locks',descriptor);else Reflect.deleteProperty(navigator,'locks')
    vi.restoreAllMocks();vi.useRealTimers();vi.unstubAllGlobals()
  }
})

it('opens creation as the planner only and can be reopened after closing', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} })
  vi.stubGlobal('localStorage',{getItem:()=>null,setItem:()=>{},removeItem:()=>{}})
  const descriptor=Object.getOwnPropertyDescriptor(navigator,'locks')
  Object.defineProperty(navigator,'locks',{configurable:true,value:{}})
  const session={sessionId:'trip-dialog',token:'fixture',user:{id:43,username:'owner',displayName:'Owner',email:''}}
  const request=vi.fn(async()=>Response.json({trips:[],nextCursor:null}))
  const passport={data:{isOwner:true,visibility:'details'},busy:false,error:false,retry:()=>{}} as unknown as ReturnType<typeof useTravelPassport>
  const host=document.createElement('div'), root=createRoot(host), t=createUiTranslator('vi')
  document.body.append(host)
  const button=(label:string)=>[...document.querySelectorAll('button')].find(b=>b.textContent===label)!
  try{
    await act(async()=>root.render(<SessionContext.Provider value={{session,sessionRef:{current:session}}}><ProfileTravelManager createOnOpen request={request} username="owner" sessionKey={session.sessionId} passport={passport}/></SessionContext.Provider>))
    for(let round=0;round<2;round++){
      await act(async()=>button(t('profile.previewCreateTrip')).click())
      const dialog=document.querySelector('[role="dialog"]')!
      expect(dialog.textContent).toContain(t('profile.tripWhere'))
      expect(dialog.querySelector('select')!.value).toBe('Ninh Bình')
      expect(dialog.querySelector('input[type="file"]')).not.toBeNull()
      expect(dialog.textContent).not.toContain(t('profile.passportVisibility'))
      await act(async()=>dialog.querySelector<HTMLButtonElement>(`button[aria-label="${t('common.ui.closeDialog')}"]`)!.click())
      expect(document.querySelector('[role="dialog"]')).toBeNull()
    }
  }finally{
    await act(async()=>root.unmount());host.remove();vi.unstubAllGlobals()
    if(descriptor)Object.defineProperty(navigator,'locks',descriptor);else Reflect.deleteProperty(navigator,'locks')
  }
})

it('uploads a cover photo and sends it with the new trip', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const records = new Map<string,string>()
  vi.stubGlobal('localStorage',{getItem:(key:string)=>records.get(key)??null,setItem:(key:string,value:string)=>{records.set(key,value)},removeItem:(key:string)=>{records.delete(key)}})
  const descriptor=Object.getOwnPropertyDescriptor(navigator,'locks')
  Object.defineProperty(navigator,'locks',{configurable:true,value:{request:async (_:string,_opts:unknown,callback:(lock:object)=>Promise<unknown>)=>callback({})}})
  vi.stubGlobal('fetch',vi.fn(async()=>new Response(null,{status:200})))
  URL.createObjectURL=vi.fn(()=>'blob:cover'); URL.revokeObjectURL=vi.fn()
  const session={sessionId:'trip-cover',token:'fixture',user:{id:44,username:'owner',displayName:'Owner',email:''}}
  const trip={id:'f80cf213-80a8-4fc0-979e-b791ccb96ef5',title:'Trip',destination:'Da Nang',startDate:'2026-12-20',endDate:'2026-12-21',shared:false,current:false,lookingForCompanion:false}
  let sent:Record<string,unknown>|undefined
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    if(path==='/api/media/presign')return Response.json({kind:'image',storageRef:'feed/44/a.png',uploadUrl:'https://upload.test/a'})
    if(init?.method==='PUT'){sent=JSON.parse(String(init.body));return Response.json(trip)}
    return Response.json({trips:[],nextCursor:null})
  })
  const passport={data:{isOwner:true,visibility:'details'},busy:false,error:false,retry:()=>{}} as unknown as ReturnType<typeof useTravelPassport>
  const host=document.createElement('div'), root=createRoot(host), t=createUiTranslator('vi')
  document.body.append(host)
  try{
    await act(async()=>root.render(<SessionContext.Provider value={{session,sessionRef:{current:session}}}><ProfileTravelManager inline editTrip={trip} request={request} username="owner" sessionKey={session.sessionId} passport={passport}/></SessionContext.Provider>))
    const input=host.querySelector<HTMLInputElement>('input[type="file"]')!
    Object.defineProperty(input,'files',{value:[new File(['x'],'a.png',{type:'image/png'})]})
    await act(async()=>{input.dispatchEvent(new Event('change',{bubbles:true}))})
    expect(host.textContent).toContain(t('common.ui.changeCover'))
    await act(async()=>[...host.querySelectorAll('button')].find(b=>b.type==='submit'&&b.textContent===t('common.save'))!.click())
    expect(sent?.coverImage).toEqual({storageRef:'feed/44/a.png',name:'a.png',sizeBytes:1,contentType:'image/png',kind:'image'})
  }finally{
    await act(async()=>root.unmount());host.remove();vi.unstubAllGlobals()
    if(descriptor)Object.defineProperty(navigator,'locks',descriptor);else Reflect.deleteProperty(navigator,'locks')
  }
})
