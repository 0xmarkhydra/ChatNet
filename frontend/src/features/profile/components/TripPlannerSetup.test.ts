import { describe, expect, it, vi } from 'vitest'
import { finishTripSetup, type TripSetup } from './TripPlannerSetup'
import { plannerDays } from './TripPlannerFields'
const plan:TripSetup={trip:{id:'trip',title:'Trip',destination:'Nha Trang',startDate:'2026-12-20',endDate:'2026-12-22',shared:false,current:false,lookingForCompanion:false},confirmed:true,
  stages:[{id:'first',day:'2026-12-20',note:'Arrive',placeId:'place-one',postId:null},{id:'second',day:'2026-12-21',note:'Beach',placeId:'place-two',postId:null}],invitees:['friend-one','friend-two']}
describe('trip planning',()=>{
  it('generates calendar days inclusively and rejects reversed dates',()=>{
    expect(plannerDays('2026-12-31','2027-01-02')).toEqual(['2026-12-31','2027-01-01','2027-01-02'])
    expect(plannerDays('2027-01-03','2027-01-02')).toEqual([])
    expect(plannerDays('','')).toEqual([])
  })
  it('never writes stages or invitations before the trip is confirmed',async()=>{
    const request=vi.fn()
    await expect(finishTripSetup(request,{...plan,confirmed:false},new AbortController().signal,vi.fn())).rejects.toThrow()
    expect(request).not.toHaveBeenCalled()
  })
  it('keeps confirmed steps and retries only remaining UUIDs after a failure',async()=>{
    let latest=plan, fail=true
    const request=vi.fn(async(path:string,init?:RequestInit)=>{
      if(path.endsWith('/second')&&fail){fail=false;return new Response(null,{status:503})}
      return new Response(null,{status:204})
    })
    const progress=(next:TripSetup)=>{latest=next}
    await expect(finishTripSetup(request,plan,new AbortController().signal,progress)).rejects.toThrow()
    expect(latest.stages.map(s=>s.id)).toEqual(['second'])
    expect(latest.invitees).toEqual(plan.invitees)
    await finishTripSetup(request,latest,new AbortController().signal,progress)
    expect(request.mock.calls.map(([path])=>path)).toEqual([
      '/api/feed/travel/me/trips/trip/stages/first',
      '/api/feed/travel/me/trips/trip/stages/second',
      '/api/feed/travel/me/trips/trip/stages/second',
      '/api/feed/travel/me/trips/trip/members/friend-one',
      '/api/feed/travel/me/trips/trip/members/friend-two',
    ])
    expect(JSON.parse(String(request.mock.calls[1][1]?.body))).toMatchObject({id:'second',placeId:'place-two',version:0})
    expect(latest.stages).toEqual([])
    expect(latest.invitees).toEqual([])
  })
  it('does not resend successful invitations when the next one fails',async()=>{
    let latest={...plan,stages:[]},fail=true
    const request=vi.fn(async(path:string)=>{
      if(path.endsWith('/friend-two')&&fail){fail=false;return new Response(null,{status:503})}
      return new Response(null,{status:204})
    })
    const progress=(next:TripSetup)=>{latest={...next,stages:[]}}
    await expect(finishTripSetup(request,latest,new AbortController().signal,progress)).rejects.toThrow()
    expect(latest.invitees).toEqual(['friend-two'])
    await finishTripSetup(request,latest,new AbortController().signal,progress)
    expect(request.mock.calls.filter(([p])=>p.endsWith('/friend-one'))).toHaveLength(1)
    expect(latest.invitees).toEqual([])
  })
})
