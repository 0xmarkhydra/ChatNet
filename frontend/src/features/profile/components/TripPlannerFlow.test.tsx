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
    const save=[...host.querySelectorAll('button')].find(b=>b.type==='submit'&&b.textContent===t('common.save'))!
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
