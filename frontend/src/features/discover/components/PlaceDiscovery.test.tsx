// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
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
async function show(request:ApiRequest,id:string|null=null,locale:'vi'|'en'|'ja'|'zh'|'ko'='en',onCheckIn?:()=>void){
  await act(async()=>root.render(<MemoryRouter><UiLocaleContext.Provider value={{locale}}>
    <PlaceDiscovery placeId={id} search="" request={request} username={onCheckIn ? 'mai' : undefined} onCheckIn={onCheckIn}/>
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
it('filters map and cards together using only local coordinates',async()=>{
  const request=vi.fn(async (_path:string)=>ok([place,province]))
  vi.mocked(getCurrentPositionSmart).mockResolvedValueOnce({coords:{latitude:11.94,longitude:108.43}} as GeolocationPosition)
  await show(request)
  await click('Near me')
  await click('Map')
  expect(host.querySelectorAll('article')).toHaveLength(1)
  expect(host.textContent).toContain('About 0.8 km')
  expect(host.querySelector('output')?.textContent).toBe(place.id)
  expect(request).toHaveBeenCalledTimes(1)
  expect(request.mock.calls[0][0]).not.toContain('11.94')
})
it('opens Google Maps with only the selected destination and no location request', async () => {
  const request = vi.fn(async (path: string) => ok(path.includes('/posts?') ? {items:[], hasMore:false} : [place]))
  await show(request, place.id)
  const directions = host.querySelector<HTMLAnchorElement>('a[href^="https://www.google.com/maps/dir/"]')!
  const url = new URL(directions.href)
  expect(Object.fromEntries(url.searchParams)).toEqual({api:'1', destination:'11.94,108.4375'})
  expect(directions.target).toBe('_blank')
  expect(directions.relList.contains('noreferrer')).toBe(true)
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
})

it('keeps post navigation separate from reporting and translates the preview', async () => {
  const item = {id:9, author:'mai', authorDisplayName:'Mai', content:'Một ngày đẹp trời', createdAt:'2026-10-02T00:00:00Z'}
  const request = vi.fn(async (path:string, _options?:RequestInit) =>
    ok(path.includes('/posts?') ? {items:[item], hasMore:false} : [place]))
  await show(request, place.id)
  const link = host.querySelector('article a[href="/mai/post/9"]')!
  expect(link.textContent).toContain(item.content)
  expect(link.textContent).toContain(place.name)
  expect(link.querySelector('time')?.dateTime).toBe(item.createdAt)
  expect(link.querySelector('button')).toBeNull()
  expect(link.textContent).toContain('View post details')
  await click('Report unrelated post')
  await click('Cancel')
  expect(request.mock.calls.some(([path]) => path === '/api/feed/reports')).toBe(false)
  await click('Report unrelated post')
  await act(async () => host.querySelector<HTMLButtonElement>('article button[type="submit"]')!.click())
  expect(request).toHaveBeenCalledWith('/api/feed/reports', expect.objectContaining({
    method:'POST', body:JSON.stringify({targetType:'post', targetId:9, reason:'Unrelated place: ' + place.id}),
  }))
  expect(host.querySelector('article [role="status"]')?.textContent).toBe('Submitted for review')
  await show(request, place.id, 'vi')
  expect(host.querySelector('article a')?.textContent).toContain(item.content)
  expect(host.querySelector('article a')?.textContent).not.toContain('View post details')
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
it('finds a destination beyond the first page and deduplicates overlapping results',async()=>{
  const request=vi.fn(async(path:string)=>{
    if(path.includes('/posts?')) return ok({items:[],hasMore:false})
    if(path.includes('offset=80')) return ok([province,place])
    return ok([province,...Array.from({length:79},(_,i)=>({...place,id:'other-'+i,provinceCode:'01'}))])
  })
  await show(request,place.id)
  expect(host.querySelector('h2')?.textContent).toBe(place.name)
  expect(host.querySelectorAll('a[href*="vn-68"]')).toHaveLength(1)
  expect(request).toHaveBeenCalledTimes(3)
})

it('follows new global search terms without restoring the first term',async()=>{
  const request=vi.fn(async (_path:string)=>ok([place,province]))
  const render = async (search:string) => {
    await act(async()=>root.render(<MemoryRouter><PlaceDiscovery placeId={null} search={search} request={request}/></MemoryRouter>))
    await act(async()=>vi.advanceTimersByTimeAsync(300))
  }
  await render('hanoi')
  await render('da lat')
  expect(host.querySelector('input')?.value).toBe('da lat')
  expect(request.mock.calls.at(-1)?.[0]).toContain('q=da+lat')
})

it('keeps the detail bookmark and correction form working with the shared controls', async () => {
  const request=vi.fn(async (path:string, _init?:RequestInit) =>
    ok(path.includes('/posts?') ? {items:[],hasMore:false} : [place,province]))
  await show(request, place.id)
  await click('Save place · Đà Lạt')
  expect(request).toHaveBeenCalledWith('/api/feed/places/wd-Q25281/save',{method:'PUT'})
  const bookmark=host.querySelector('[aria-label="Remove from saved · Đà Lạt"]')
  expect(bookmark?.getAttribute('aria-pressed')).toBe('true')
  await click('Suggest a correction')
  const note=host.querySelector('textarea')!
  const submit=host.querySelector<HTMLButtonElement>('button[type="submit"]')!
  expect(submit.disabled).toBe(true)
  await act(async () => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(note,'Correct location name')
    note.dispatchEvent(new Event('input',{bubbles:true}))
  })
  expect(submit.disabled).toBe(false)
  await act(async () => submit.click())
  expect(request).toHaveBeenCalledWith('/api/feed/places/wd-Q25281/feedback',{
    method:'PUT', headers:{'Content-Type':'application/json'}, body:JSON.stringify({note:'Correct location name'}),
  })
})

it('combines real post categories with saved places and applies them to the map',async()=>{
  const request=vi.fn(async (_path:string)=>ok([{...place,categories:['nature','food'],saved:true},province]))
  await show(request)
  await click('Scenery')
  await click('Saved')
  await click('Map')
  expect(host.querySelector('output')?.textContent).toBe(place.id)
  expect(host.querySelector('article a')?.getAttribute('href')).toContain('category=scenery')
  await click('Stays')
  expect(host.querySelector('article')).toBeNull()
  await click('Clear filters')
  expect(host.querySelectorAll('article')).toHaveLength(2)
})
it('orders by proximity across province boundaries and checks in only by explicit action',async()=>{
  const near={...place,id:'near',name:'Near',provinceCode:'01',latitude:11.95}
  const farther={...place,id:'farther',name:'Farther',latitude:12.1}
  const far={...place,id:'far',name:'Far',latitude:14}
  const request=vi.fn(async(path:string)=>ok(path.includes('/posts?') ? {items:[],hasMore:false} : [place,farther,province,far,near]))
  const checkIn=vi.fn()
  await show(request,place.id,'en',checkIn)
  expect(checkIn).not.toHaveBeenCalled()
  await click('Map')
  expect(host.querySelector('output')?.textContent).toBe(place.id+',near,farther')
  await click('Check-in')
  expect(checkIn).toHaveBeenCalledWith({id:place.id,name:place.name})
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  expect(request).toHaveBeenCalledTimes(2)
})
it('loads only the requested gallery, handles failures and deduplicates photos across pages',async()=>{
  const photo={id:20,author:'mai',postId:9,url:'https://example.org/photo.jpg',kind:'image'}
  let failed=false
  const request=vi.fn(async(path:string)=>{
    if(path.endsWith('/media')) return ok({items:[photo,{...photo,id:19,url:'invalid'}],nextCursor:19})
    if(path.endsWith('/media?before=19')) {
      if(!failed){failed=true;return {ok:false} as Response}
      return ok({items:[photo,{...photo,id:18,kind:'video'}],nextCursor:null})
    }
    return ok(path.includes('/posts?') ? {items:[],hasMore:false} : [place])
  })
  await show(request,place.id)
  expect(request).toHaveBeenCalledTimes(2)
  await click('Community photos and videos')
  expect(request.mock.calls.at(-1)?.[0]).toBe('/api/feed/places/wd-Q25281/media')
  const gallery=host.querySelector('section[aria-label="Community photos and videos"]')!
  expect(gallery.querySelectorAll('img')).toHaveLength(1)
  await click('More photos and videos')
  await act(async()=>gallery.querySelector<HTMLButtonElement>('button:last-child:not([aria-label])')!.click())
  expect(gallery.querySelectorAll('img')).toHaveLength(1)
  expect(gallery.querySelectorAll('video')).toHaveLength(1)
  expect(gallery.querySelectorAll('a')).toHaveLength(2)
})
it('adds and removes a stop in an existing trip from the place detail',async()=>{
  const trip={id:'my-trip',title:'Trekking',destination:'VN',startDate:'2027-01-01',endDate:'2027-01-02',current:false,shared:true,lookingForCompanion:false}
  const request=vi.fn(async(path:string,_init?:RequestInit)=>{
    if(path.includes('/trips?')) return ok({trips:[trip],nextCursor:null})
    return ok(path.includes('/posts?') ? {items:[],hasMore:false} : [place])
  })
  await show(request,place.id,'en',vi.fn())
  await click('Add to trip')
  const target=document.querySelector<HTMLButtonElement>('[role="dialog"] button[aria-pressed]')!
  expect(target.textContent).toContain(trip.title)
  for (const method of ['PUT','DELETE']){
    await act(async()=>target.click())
    expect(request).toHaveBeenLastCalledWith('/api/feed/travel/me/trips/my-trip/places/wd-Q25281',expect.objectContaining({method}))
    expect(target.getAttribute('aria-pressed')).toBe(String(method==='PUT'))
  }
})

it('opens posts in the selected category when the destination matches',async()=>{
  const request=vi.fn(async(path:string)=>ok(path.includes('/posts?') ? {items:[],hasMore:false} : [{...place,categories:['nature']}]))
  await act(async()=>root.render(<MemoryRouter initialEntries={['/discover?tab=places&category=scenery&place='+place.id]}>
    <PlaceDiscovery request={request} placeId={place.id} search=""/>
  </MemoryRouter>))
  await act(async()=>vi.advanceTimersByTimeAsync(300))
  expect(request.mock.calls.at(-1)?.[0]).toBe('/api/feed/places/wd-Q25281/posts?kind=scenery')
})
it('ignores a late GPS result after clearing place filters', async()=>{
  let finish!:(position:GeolocationPosition)=>void
  vi.mocked(getCurrentPositionSmart).mockReturnValueOnce(new Promise(resolve=>{finish=resolve}))
  await show(async()=>ok([{...place,saved:true},province]))
  await click('Saved')
  await click('Near me')
  await click('Clear filters')
  await act(async()=>finish({coords:{latitude:11.94,longitude:108.43}} as GeolocationPosition))
  expect(host.querySelectorAll('article')).toHaveLength(2)
  expect(host.querySelector('button[aria-pressed=true]')?.textContent).toBe('All')
})
it('renders only one ranked page, retries an append and sends filters to the backend', async()=>{
  const rows=Array.from({length:165},(_,i)=>({...place,id:'poi-'+i,saved:i===163,categories:['food']}))
  let fail=true
  const request=vi.fn(async(path:string)=>{
    const params=new URL(path,'https://test.invalid').searchParams
    const start=Number(params.get('offset'))
    const limit=Number(params.get('limit'))
    if (start===24 && fail) {fail=false; return Response.json({}, {status:503})}
    const matches=params.has('saved')?rows.filter(p=>p.saved):rows
    return Response.json({items:matches.slice(start,start+limit),total:matches.length,
      regions:[{id:'68',name:'Lâm Đồng'}],nextOffset:start+limit<matches.length?start+limit:null})
  })
  await show(request)
  expect(request).toHaveBeenCalledOnce()
  expect(host.querySelectorAll('article')).toHaveLength(24)
  await click('Load more places')
  expect(host.querySelectorAll('article')).toHaveLength(24)
  await act(async()=>[...host.querySelectorAll('button')].find(b=>b.textContent?.includes('Try again'))!.click())
  expect(host.querySelectorAll('article')).toHaveLength(48)
  await click('Saved')
  expect(request.mock.calls.at(-1)?.[0]).toContain('saved=1')
  expect(host.querySelectorAll('article')).toHaveLength(1)
  expect(host.querySelector('#place-poi-163')).toBeTruthy()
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


it('uses exact place photos with attribution and never borrows a photo for unknown places', async () => {
  const bridge = {...place, id:'wd-Q10752403', name:'Cầu Thê Húc', kind:'poi', province:'Hà Nội', source:'Q10752403'}
  const market = {...place, id:'wd-Q3232879', name:'Chợ Bến Thành', kind:'poi', province:'Hồ Chí Minh', source:'Q3232879'}
  const request = vi.fn(async () => ok([bridge, market, province]))
  await show(request)
  const cards = [...host.querySelectorAll('article')]
  expect(cards).toHaveLength(3)
  const bridgeImage = cards[0].querySelector('img')!
  const marketImage = cards[1].querySelector('img')!
  expect(bridgeImage.src).toContain('/places/Q10752403.jpg')
  expect(marketImage.src).toContain('/places/Q3232879.jpg')
  expect(decodeURIComponent(cards[0].querySelector<HTMLAnchorElement>('a[href*="commons.wikimedia"]')!.href)).toContain('Cầu_thê_húc_Hà_nội_vietnam')
  expect(decodeURIComponent(cards[1].querySelector<HTMLAnchorElement>('a[href*="commons.wikimedia"]')!.href)).toContain('Ben_Thanh_market_in_Vietnam')
  expect(cards[0].textContent).toContain('trungydang')
  expect(cards[1].textContent).toContain('CC BY-SA 2.0')
  expect(cards[2].querySelector('img')).toBeNull()
  await act(async()=>bridgeImage.dispatchEvent(new Event('error')))
  expect(cards[0].querySelector('img')).toBeNull()
  expect(cards[1].querySelector('img')).not.toBeNull()
})