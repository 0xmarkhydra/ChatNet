// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach,beforeEach,expect,it,vi } from 'vitest'
import { UiLocaleContext,createUiTranslator } from '@/shared/i18n/locale'
import { readVisitedPlaces } from '../api/visitedPlaces'
import type { ProfileRequest } from '../api/profile'
import VisitedPlaces from './VisitedPlaces'

const spot = {postId:30,label:'Nhà của Mây',country:'',province:'',media:[],visits:2,createdAt:'2026-01-05T12:00:00Z'}
const older = {...spot,postId:10,label:'Kyoto',country:'JP',visits:1}
const response = (items:unknown[],nextCursor:number|null=null) => Response.json({items,nextCursor})
let root:Root, host:HTMLDivElement
beforeEach(()=>{
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
  host=document.createElement('div')
  document.body.append(host)
  root=createRoot(host)
})
afterEach(()=>{
  act(()=>root.unmount())
  host.remove()
  vi.unstubAllGlobals()
})
async function render(request:ProfileRequest, locale='en',region=0,search=''){
  const passport={data:null,catalog:null,error:false,busy:false,retry:vi.fn()}
  await act(async()=>root.render(<UiLocaleContext.Provider value={{locale}}>
    <VisitedPlaces request={request} passport={passport} region={region} search={search} onCheckIn={vi.fn()} onOpenId={vi.fn()}/>
  </UiLocaleContext.Provider>))
}
it('keeps a custom label, translates counts and separates unknown regions from travel abroad',async()=>{
  const request=vi.fn(async()=>response([spot,older]))
  for(const locale of ['vi','en','zh','ja','ko']){
    await render(request,locale)
    const t=createUiTranslator(locale)
    expect(host.textContent).toContain(spot.label)
    expect(host.textContent).toContain(t('profile.visitCount',{count:2}))
    expect(host.textContent).toContain(t('profile.visitUnknown'))
  }
  await render(request,'en',2)
  expect(host.textContent).not.toContain(spot.label)
  expect(host.textContent).toContain('Kyoto')
  await render(request,'en',0,'nha cua may')
  expect(host.textContent).toContain(spot.label)
  expect(host.textContent).not.toContain('Kyoto')
  expect(request).toHaveBeenCalledTimes(1)
})
it('preserves the first page across a failed next page and retries the same cursor',async()=>{
  const request=vi.fn<ProfileRequest>().mockResolvedValueOnce(response([spot],30))
    .mockRejectedValueOnce(Error('offline')).mockResolvedValueOnce(response([older]))
  await render(request)
  const last=()=>act(async()=>[...host.querySelectorAll('button')].at(-1)!.click())
  await last()
  expect(host.querySelector('[role=alert]')).toBeTruthy()
  expect(host.textContent).toContain(spot.label)
  await last()
  expect(request.mock.calls.map(([path])=>path)).toEqual(['/api/feed/travel/me/visited','/api/feed/travel/me/visited?before=30','/api/feed/travel/me/visited?before=30'])
  expect(host.textContent).toContain('Kyoto')
})
it('rejects repeated cursors, out-of-order and invalid media',async()=>{
  for(const page of [response([spot],30),response([older,older]),response([{...older,media:[{kind:'image',url:'javascript:bad'}]}])]){
    await expect(readVisitedPlaces(async()=>page,new AbortController().signal,undefined,30)).rejects.toThrow()
  }
})
it('cancels owner data requests when leaving the page',async()=>{
  const request=vi.fn<ProfileRequest>(()=>new Promise(()=>{}))
  await render(request)
  act(()=>root.render(null))
  expect(request.mock.calls[0][1]?.signal?.aborted).toBe(true)
})

it('searches beyond the first page and restores the loaded list on clear',async()=>{
  const request=vi.fn<ProfileRequest>().mockResolvedValueOnce(response([spot],30)).mockResolvedValueOnce(response([older]))
  await render(request)
  vi.useFakeTimers()
  try {
    await render(request,'en',0,'Kyoto')
    await act(async()=>vi.advanceTimersByTimeAsync(350))
    expect(request.mock.calls[1][0]).toBe('/api/feed/travel/me/visited?q=Kyoto')
    expect(host.textContent).toContain('Kyoto')
    await render(request)
    expect(host.textContent).toContain(spot.label)
    expect(request).toHaveBeenCalledTimes(2)
  } finally { vi.useRealTimers() }
})
