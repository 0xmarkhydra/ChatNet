// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { ApiContext } from '@/shared/context/ApiContext'
import PlaceSuggestions from './PlaceSuggestions'
import { submitPost, patchPost } from '../api/posts'

const place = {id:'wd-Q25281',name:'Đà Lạt',kind:'area',province:'Lâm Đồng',provinceCode:'68',latitude:11.94,longitude:108.4375,saved:false,source:'Q25281'}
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
it('requires explicit selection before a place ID is sent and supports unlinking',async()=>{
  const request=vi.fn(async (_path:string,_init?:RequestInit)=>ok([place]))
  const onSelect=vi.fn()
  await act(async()=>root.render(<UiLocaleContext.Provider value={{locale:'en'}}><ApiContext.Provider value={{apiFetch:request,pendingRequests:{current:new Set()},mutationRequests:{current:new Map()}}}>
    <PlaceSuggestions query="da lat" disabled={false} onSelect={onSelect}/>
  </ApiContext.Provider></UiLocaleContext.Provider>))
  await act(async()=>vi.advanceTimersByTimeAsync(300))
  expect(onSelect).not.toHaveBeenCalled()
  await act(async()=>host.querySelector('button')!.click())
  expect(onSelect).toHaveBeenCalledWith({id:place.id,name:place.name})
  const body={content:'Trip',background:'',visibility:'public' as const,attachments:[]}
  await submitPost(request,{...body,placeId:place.id})
  expect(JSON.parse(String(request.mock.calls.at(-1)?.[1]?.body)).placeId).toBe(place.id)
  await patchPost(request,1,{...body,placeId:''})
  expect(JSON.parse(String(request.mock.calls.at(-1)?.[1]?.body)).placeId).toBe('')
})