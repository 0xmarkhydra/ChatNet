// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import { SessionContext } from '@/shared/context/SessionContext'
import type { ApiRequest } from '@/shared/types/api'
import PlaceDiscovery from './PlaceDiscovery'
import { getCurrentPositionSmart } from '../lib/geolocation'

vi.mock('../lib/geolocation',()=>({getCurrentPositionSmart:vi.fn()}))
vi.mock('./NearbyMap',()=>({default:({places}:{places:{id:string}[]})=><output>{places.map(p=>p.id).join(',')}</output>}))
const place = {id:'wd-Q25281',name:'Đà Lạt',kind:'area',province:'Lâm Đồng',provinceCode:'68',latitude:11.94,longitude:108.4375,saved:false,source:'Q25281'}
const province = {...place,id:'vn-68',name:'Lâm Đồng',kind:'province',latitude:11.69,longitude:108.04}
const ok=(data:unknown)=>({ok:true,json:async()=>data}) as Response
let host:HTMLDivElement, root:Root
beforeEach(()=>{
  vi.useFakeTimers()
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
  host=document.createElement('div')
  document.body.append(host)
  root=createRoot(host)
})
afterEach(()=>{
  act(()=>root.unmount())
  host.remove()
  vi.useRealTimers()
  vi.unstubAllGlobals()
  vi.clearAllMocks()
})
async function show(request:ApiRequest,id:string|null=null,locale:'vi'|'en'|'ja'|'zh'|'ko'='en'){
  await act(async()=>root.render(<MemoryRouter><UiLocaleContext.Provider value={{locale}}>
    <PlaceDiscovery placeId={id} search="" request={request}/>
  </UiLocaleContext.Provider></MemoryRouter>))
  await act(async()=>vi.advanceTimersByTimeAsync(300))
}
const click=async (label:string)=>act(async()=>{
  const button=[...host.querySelectorAll('button')].find(b=>b.textContent===label || b.getAttribute('aria-label')===label)
  expect(button,label).toBeDefined()
  button!.click()
})
it('keeps discovery usable on GPS denial, updates saved filter and translates all five languages',async()=>{
  const request=vi.fn(async (_path:string,_init?:RequestInit)=>ok([place,province]))
  await show(request)
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  vi.mocked(getCurrentPositionSmart).mockRejectedValueOnce(Error('denied'))
  await click('Near me')
  expect(host.textContent).toContain('Location unavailable')
  expect(host.querySelectorAll('article')).toHaveLength(2)
  await click('Save place · Đà Lạt')
  expect(request).toHaveBeenCalledWith('/api/feed/places/wd-Q25281/save',{method:'PUT'})
  await click('Saved')
  expect(host.querySelectorAll('article')).toHaveLength(1)
  await click('Remove from saved · Đà Lạt')
  expect(host.querySelectorAll('article')).toHaveLength(0)
  for(const [locale,title] of [['vi','Địa điểm'],['zh','地点'],['ja','スポット'],['ko','장소'],['en','Places']] as const){
    await show(request,null,locale)
    expect(host.querySelector('h2')?.textContent).toBe(title)
  }
})
it('saves a catalog place directly into a collection without changing its saved flag',async()=>{
  const t = createUiTranslator('en')
  const session = { token: 'mock', sessionId: 'place-collection', user: { id: 1, email: '', username: 'owner', displayName: 'Owner' } }
  const request = vi.fn(async (path:string,init?:RequestInit)=>{
    if(path === '/api/feed/travel/passports/owner/collections') return Response.json({collections:[{id:'board',title:'Travel board',shared:false}],nextCursor:null})
    if(path.endsWith('/board/items')) return Response.json({items:[],nextCursor:null})
    if(init?.method==='PUT') return new Response(null,{status:204})
    return ok([place,province])
  })
  await act(async()=>root.render(<MemoryRouter><UiLocaleContext.Provider value={{locale:'en'}}><SessionContext.Provider value={{session,sessionRef:{current:session}}}>
    <PlaceDiscovery placeId={null} search="" request={request}/>
  </SessionContext.Provider></UiLocaleContext.Provider></MemoryRouter>))
  await act(async()=>vi.advanceTimersByTimeAsync(300))
  const button=[...host.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===t('profile.boardSaveTo')+' '+String.fromCharCode(183)+' '+place.name)!
  expect(button).toBeDefined()
  await act(async()=>button.click())
  const board=[...document.querySelectorAll('button')].find(b=>b.textContent?.includes('Travel board'))!
  expect(board).toBeDefined()
  await act(async()=>board.click())
  const put=request.mock.calls.find(([,init])=>init?.method==='PUT')!
  expect(JSON.parse(String(put[1]?.body))).toMatchObject({placeId:place.id,postId:null})
  expect(request.mock.calls.some(([path])=>path.endsWith('/save'))).toBe(false)
  expect(host.textContent).toContain(t('profile.boardSavedOk'))
})
it('filters map and cards together using only local coordinates',async()=>{
  const request=vi.fn(async (_path:string)=>ok([place,province]))
  vi.mocked(getCurrentPositionSmart).mockResolvedValueOnce({coords:{latitude:11.94,longitude:108.43}} as GeolocationPosition)
  await show(request)
  await click('Near me')
  await click('Map')
  expect(host.querySelectorAll('article')).toHaveLength(1)
  expect(host.querySelector('output')?.textContent).toBe(place.id)
  expect(request).toHaveBeenCalledTimes(1)
  expect(request.mock.calls[0][0]).not.toContain('11.94')
})
it('loads a public place page, retries the cursor and links posts and topics',async()=>{
  let retry=false
  const request=vi.fn(async (path:string)=>{
    if(!path.includes('/posts?')) return ok([place,province])
    const before=path.includes('before=9')
    if(before&&!retry){retry=true;return {ok:false} as Response}
    return ok({items:[{id:before?8:9,author:'mai',topics:['Du lịch'],content:'📍 Đà Lạt\nTrip',createdAt:'2026-10-02T00:00:00Z'}],hasMore:!before})
  })
  await show(request,place.id)
  expect(host.querySelector('a[href*="tab=topics"]')).toBeTruthy()
  expect(host.querySelector('a[href*="vn-68"]')).toBeTruthy()
  await click('Load more posts')
  expect(host.querySelectorAll('article')).toHaveLength(1)
  await act(async()=>[...host.querySelectorAll('button')].find(b=>b.textContent?.includes('Try again'))?.click())
  expect(host.querySelectorAll('article')).toHaveLength(2)
  expect(request.mock.calls.at(-1)?.[0]).toContain('before=9')
})

it('uses exact place photos with attribution and never borrows a photo for unknown places', async () => {
  const bridge = {...place, id:'wd-Q10752403', name:'Cầu Thê Húc', kind:'poi', province:'Hà Nội', source:'Q10752403'}
  const market = {...place, id:'wd-Q3232879', name:'Chợ Bến Thành', kind:'poi', province:'Hồ Chí Minh', source:'Q3232879'}
  const request = vi.fn(async () => ok([bridge, market, province]))
  await show(request)
  const cards = [...host.querySelectorAll('article')]
  expect(cards).toHaveLength(3)
  const bridgeImage = cards[0].querySelector('img')!
  const marketImage = cards[1].querySelector('img')!
  expect(decodeURIComponent(bridgeImage.src)).toContain('Cầu_thê_húc_Hà_nội_vietnam')
  expect(decodeURIComponent(marketImage.src)).toContain('Ben_Thanh_market_in_Vietnam')
  expect(cards[0].textContent).toContain('trungydang / Wikimedia Commons')
  expect(cards[1].textContent).toContain('CC BY-SA 2.0')
  expect(cards[2].querySelector('img')).toBeNull()
  await act(async()=>bridgeImage.dispatchEvent(new Event('error')))
  expect(cards[0].querySelector('img')).toBeNull()
  expect(cards[1].querySelector('img')).not.toBeNull()
})
