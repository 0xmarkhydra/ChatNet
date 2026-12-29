// @vitest-environment jsdom
import {act} from 'react'
import {createRoot} from 'react-dom/client'
import {MemoryRouter} from 'react-router-dom'
import {afterEach,expect,it,vi} from 'vitest'
import {UiLocaleContext} from '@/shared/i18n/locale'
import type {ApiRequest} from '@/shared/types/api'
import TravelCommunity from './TravelCommunity'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
const roots:ReturnType<typeof createRoot>[]=[]
afterEach(async()=>{for(const root of roots.splice(0))await act(async()=>root.unmount());document.body.innerHTML='';vi.restoreAllMocks()})
const json=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{'Content-Type':'application/json'}})
const fixture={id:1,kind:'question',title:'Hiking question',body:'Which route?',placeId:'vn-01',placeName:'Hanoi',topicKey:'trekking',topic:'Trekking',startDate:'',endDate:'',capacity:0,owner:true,userId:7,username:'owner',published:true,cancelled:false,joined:'',count:1}
const place={id:'vn-01',name:'Hanoi',kind:'province',province:'Hanoi',provinceCode:'01',latitude:21,longitude:105}
function mount(request:ApiRequest){
  const host=document.createElement('div');document.body.append(host)
  const root=createRoot(host);roots.push(root)
  const render=async()=>act(async()=>root.render(<UiLocaleContext.Provider value={{locale:'en'}}><MemoryRouter><TravelCommunity request={request}/></MemoryRouter></UiLocaleContext.Provider>))
  const button=(label:string)=>[...host.querySelectorAll('button')].find(b=>b.textContent?.trim()===label)
  const click=async(label:string)=>{const b=button(label);expect(b,label).toBeTruthy();await act(async()=>b!.click())}
  return {host,render,click}
}
function mockBase(path:string){
  if(path.startsWith('/api/feed/places?'))return json([place])
  if(path.startsWith('/api/feed/topics?'))return json([{key:'trekking',name:'Trekking'}])
  if(path.endsWith('/trips'))return json([])
  return null
}
function setValue(el:HTMLInputElement|HTMLTextAreaElement|HTMLSelectElement,value:string){
  const proto=el instanceof HTMLInputElement?HTMLInputElement.prototype:el instanceof HTMLTextAreaElement?HTMLTextAreaElement.prototype:HTMLSelectElement.prototype
  Object.getOwnPropertyDescriptor(proto,'value')!.set!.call(el,value)
  el.dispatchEvent(new Event(el instanceof HTMLSelectElement?'change':'input',{bubbles:true}))
}
it('creates privately by default and retries the same draft ID and body after a network error',async()=>{
  const writes:{path:string;body:string}[]=[]
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    const base=mockBase(path);if(base)return base
    if(init?.method==='PUT'){writes.push({path,body:String(init.body)});if(writes.length===1)throw Error('offline');return json({id:1})}
    return json({items:[],hasMore:false})
  })
  const view=mount(request);await view.render();await view.click('Create')
  const form=[...view.host.querySelectorAll('form')].find(f=>f.querySelector('textarea'))!
  await act(async()=>{
    setValue(form.querySelector('input[type="text"],input:not([type])')! as HTMLInputElement,'Hiking question')
    setValue(form.querySelector('textarea')!,'Which route?')
    setValue(form.querySelectorAll('select')[0],'vn-01')
    setValue(form.querySelectorAll('select')[1],'trekking')
  })
  expect(form.querySelector<HTMLInputElement>('input[type=checkbox]')!.checked).toBe(false)
  await act(async()=>form.dispatchEvent(new Event('submit',{bubbles:true,cancelable:true})))
  expect(writes).toHaveLength(1);expect(JSON.parse(writes[0].body)).toMatchObject({published:false,placeId:'vn-01',topicKey:'trekking'})
  await view.click('Try again')
  expect(writes).toHaveLength(2);expect(writes[1]).toEqual(writes[0])
  expect(request.mock.calls.some(([p])=>p.includes('mine=1'))).toBe(true)
})
it('loads answers and only lets the question owner mark a helpful answer',async()=>{
  let helpful=false
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    const base=mockBase(path);if(base)return base
    if(path.includes('/helpful')){helpful=true;return new Response(null,{status:204})}
    if(path.includes('/answers'))return json({items:[{id:2,userId:8,username:'guide',body:'Public trail',mine:false,helpful}],hasMore:false})
    return json({items:[fixture],hasMore:false})
  })
  const view=mount(request);await view.render();await view.click('Answers · 1');await view.click('Mark helpful')
  expect(request).toHaveBeenCalledWith('/api/feed/community/entry/1/answer/2/helpful',expect.objectContaining({method:'PUT'}))
  expect(view.host.textContent).toContain('Helpful answer')
})
it('loads experience recommendations only after selecting a place and supports withdrawing opt-in',async()=>{
  let enabled=true
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    const base=mockBase(path);if(base)return base
    if(path.endsWith('/local-preference')){if(init?.method==='PUT'){enabled=JSON.parse(String(init.body)).enabled;return new Response(null,{status:204})}return json({enabled})}
    if(path.includes('/locals?'))return json({items:[{userId:9,username:'local',posts:2,examplePost:42}],hasMore:false})
    return json({items:[],hasMore:false})
  })
  const view=mount(request);await view.render();await view.click('Local experience')
  expect(request.mock.calls.some(([p])=>p.includes('/locals?'))).toBe(false)
  await act(async()=>setValue(view.host.querySelector('select')!,'vn-01'))
  expect(view.host.textContent).toContain('@local')
  expect(view.host.querySelector('a[href="/feed/posts/42"]')).not.toBeNull()
  await act(async()=>view.host.querySelector<HTMLInputElement>('input[type=checkbox]')!.click())
  expect(enabled).toBe(false)
})