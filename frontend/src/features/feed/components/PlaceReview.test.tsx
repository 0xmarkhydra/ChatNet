// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import FeedModeration from './FeedModeration'

const path = '/api/feed/moderation/places'
const row = {id:34, revision:2, name:'Đà Lạt', placeId:'wd-Q25281', note:'Please add an alias'}
const ok = (data:unknown) => ({ok:true,status:200,json:async()=>data}) as Response
const host = document.createElement('div')
let root: ReturnType<typeof createRoot>
async function show(allowed:boolean) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
  document.body.append(host)
  root = createRoot(host)
  let conflict = true
  const request = vi.fn(async (url:string, init?:RequestInit) => {
    if (url.endsWith('/me')) return ok({moderator:allowed})
    if (url === path) return ok(conflict ? [row] : [])
    if (init?.method === 'PUT') {
      if (conflict) { conflict = false; return {ok:false,status:409} as Response }
      return ok(null)
    }
    return ok([])
  })
  const render = async (locale:string) => act(async()=>root.render(
    <MemoryRouter><UiLocaleContext.Provider value={{locale}}>
      <FeedModeration request={request} onRemoved={vi.fn()}/>
    </UiLocaleContext.Provider></MemoryRouter>
  ))
  await render('en')
  return {request,render}
}
afterEach(()=>{
  act(()=>root.unmount())
  host.remove()
  vi.unstubAllGlobals()
})
it('does not fetch suggestions before permission and explicit expansion',async()=>{
  const {request} = await show(false)
  expect(host.textContent).toBe('')
  expect(request).toHaveBeenCalledTimes(1)
})
it('keeps the draft on conflict and switches language without reloading',async()=>{
  const {request,render} = await show(true)
  expect(request.mock.calls.some(([url])=>url===path)).toBe(false)
  await act(async()=>[...host.querySelectorAll('button')].find(b=>b.textContent==='Review place suggestions')!.click())
  expect(host.querySelector('a')?.href).toContain(row.placeId)
  const field = host.querySelector('input')!
  field.value = '  Dalat City  '
  const submit = async()=>act(async()=>host.querySelector<HTMLButtonElement>('button[type=submit]')!.click())
  await submit()
  const [url,init] = request.mock.calls.at(-1)!
  expect(url).toBe(path+'/34')
  expect(JSON.parse(String(init?.body))).toEqual({revision:2,decision:'alias',alias:'Dalat City'})
  const warnings = new Set<string>()
  for(const lang of ['vi','en','zh','ja','ko']){
    await render(lang)
    expect(host.querySelector('input')?.value).toBe('  Dalat City  ')
    warnings.add(host.querySelector('[role=alert]')!.textContent!)
  }
  expect(warnings.size).toBe(5)
  await submit()
  expect(host.querySelector('article')).toBeNull()
  expect(host.querySelector('[role=alert]')).toBeNull()
})
