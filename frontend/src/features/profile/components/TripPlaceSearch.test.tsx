// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { TripPlaceSearch } from './TripPlannerFields'
import type { Place } from '@/shared/api/places'
it('uses shared search and ghost buttons, selects by keyboard, clears and closes outside',async()=>{
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT',true)
  vi.useFakeTimers()
  const host=document.createElement('div')
  document.body.append(host)
  const root=createRoot(host)
  const place:Place={id:'nt',name:'Nha Trang',province:'Khanh Hoa',provinceCode:'56',kind:'area',latitude:12.24,longitude:109.19,saved:false,source:'catalog'}
  const request=vi.fn(async()=>Response.json([place]))
  const select=vi.fn()
  function Harness(){
    const [value,setValue]=useState<string|null>(null)
    return <><TripPlaceSearch request={request} disabled={false} value={value} onSelect={p=>{select(p);setValue(p?.id??null)}}/><button type="button" id="outside">Outside</button></>
  }
  try{
    await act(async()=>root.render(<Harness/>))
    const input=host.querySelector<HTMLInputElement>('[role="combobox"]')!
    expect(host.querySelector('[data-slot="search-field"]')).not.toBeNull()
    await act(async()=>input.focus())
    expect(host.querySelector('[data-slot="skeleton"]')).not.toBeNull()
    await act(async()=>vi.advanceTimersByTimeAsync(300))
    const row=host.querySelector('[role="option"]')!
    expect(row.getAttribute('data-slot')).toBe('button')
    expect(row.textContent).toContain('Nha Trang')
    await act(async()=>input.dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',bubbles:true})))
    expect(input.getAttribute('aria-activedescendant')).toBe(row.id)
    await act(async()=>input.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true})))
    expect(select).toHaveBeenLastCalledWith(place)
    expect(input.value).toBe('Nha Trang')
    expect(host.querySelector('[role="listbox"]')).toBeNull()
    await act(async()=>host.querySelector<HTMLButtonElement>('[data-slot="search-field"] button')!.click())
    expect(select).toHaveBeenLastCalledWith(null)
    expect(input.value).toBe('')
    await act(async()=>input.click())
    expect(input.getAttribute('aria-expanded')).toBe('true')
    await act(async()=>host.querySelector('#outside')!.dispatchEvent(new Event('pointerdown',{bubbles:true})))
    expect(input.getAttribute('aria-expanded')).toBe('false')
  }finally{await act(async()=>root.unmount());host.remove();vi.useRealTimers();vi.unstubAllGlobals()}
})
