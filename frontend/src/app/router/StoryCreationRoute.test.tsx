// @vitest-environment jsdom
import { act, useContext, useLayoutEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, Outlet, useLocation } from 'react-router-dom'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { AppRouteTree } from './RouteTree'
import { PostMediaRouteProvider } from '../../features/feed/components/PostMediaRouteProvider'
import { StoryNavigationContext } from '../../features/feed/hooks/useStoryViewerRoute'
import { storyCreationBackground, useStoryCreationRoute } from '../../features/feed/hooks/useStoryCreationRoute'
import type { StoryDraft } from '../../features/feed/types'

beforeEach(() => { vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true) })
afterEach(() => vi.unstubAllGlobals())

function Page() {
  const [count, setCount] = useState(0)
  const location = useLocation()
  return <div data-page><button onClick={() => setCount(n => n+1)}>{count}</button><span data-background>{location.pathname + location.search + location.hash}</span></div>
}
function Shell() {
  const [stored, setStored] = useState<StoryDraft | null>(null)
  const { storyDraft, setStoryDraft } = useStoryCreationRoute(stored, setStored)
  const { location, navigate } = useContext(StoryNavigationContext)!
  return <>
    <Outlet context={{frameClassName:'', feed:<Page/>, profile:<Page/>}}/>
    <output data-url>{location.pathname + location.search + location.hash}</output>
    <button data-open onClick={() => setStoryDraft({kind:'choose'})}>Open</button>
    <button data-back onClick={() => navigate(-1)}>Back</button>
    <button data-forward onClick={() => navigate(1)}>Forward</button>
    {storyDraft && <div data-modal={storyDraft.kind}>
      <button data-text onClick={() => setStoryDraft({kind:'text',input:{text:'draft',background:'berry'}})}>Text</button>
      <button data-close onClick={() => setStoryDraft(null)}>Close</button>
    </div>}
  </>
}
describe('Story creation overlay navigation', () => {
  for (const initial of ['/?filter=saved#feed', '/profile?tab=posts#story']) {
    it('retains the exact background and closes once from ' + initial, async () => {
      const host = document.createElement('div'); document.body.append(host)
      const root = createRoot(host)
      const click = (selector: string) => act(async () => host.querySelector<HTMLButtonElement>(selector)!.click())
      const url = () => host.querySelector('[data-url]')?.textContent
      try {
        await act(async () => root.render(<MemoryRouter initialEntries={['/chat',initial]} initialIndex={1}><PostMediaRouteProvider><AppRouteTree><Shell/></AppRouteTree></PostMediaRouteProvider></MemoryRouter>))
        const page = host.querySelector<HTMLElement>('[data-page]')!
        page.scrollTop = 270
        await click('[data-page] button')
        await click('[data-open]')
        expect(url()).toBe('/stories/create')
        expect(host.querySelector('[data-page]')).toBe(page)
        expect(host.querySelector('[data-background]')?.textContent).toBe(initial)
        await click('[data-text]')
        expect(url()).toBe('/stories/create/text')
        expect(host.querySelector('[data-page]')).toBe(page)
        await click('[data-close]')
        expect(url()).toBe(initial)
        expect(host.querySelector('[data-modal]')).toBeNull()
        expect(host.querySelector('[data-page]')).toBe(page)
        expect(page.scrollTop).toBe(270)
        expect(page.querySelector('button')?.textContent).toBe('1')
        await click('[data-forward]')
        expect(host.querySelector('[data-modal]')?.getAttribute('data-modal')).toBe('choose')
        await click('[data-back]')
        expect(host.querySelector('[data-modal]')).toBeNull()
        expect(url()).toBe(initial)
        expect(host.querySelector('[data-page]')).toBe(page)
      } finally { await act(async () => root.unmount()); host.remove() }
    })
  }
  it('does not issue a second close or recreate a chooser while navigation is delayed', async () => {
    const root = createRoot(document.createElement('div'))
    const navigate = vi.fn()
    const draft: StoryDraft = {kind:'text',input:{text:'unsaved',background:'berry'}}
    const background = {pathname:'/',search:'?filter=saved',hash:'#feed',key:'before',state:null}
    const location = {pathname:'/stories/create/text',search:'',hash:'',key:'open',state:{storyCreationBackground:background}}
    let controller!: ReturnType<typeof useStoryCreationRoute>
    function Probe() {
      const [stored, setStored] = useState<StoryDraft | null>(draft)
      const value = useStoryCreationRoute(stored,setStored)
      useLayoutEffect(() => { controller = value }, [value])
      return null
    }
    try {
      await act(async () => root.render(<MemoryRouter><StoryNavigationContext.Provider value={{location,navigate}}><Probe/></StoryNavigationContext.Provider></MemoryRouter>))
      await act(async () => { controller.setStoryDraft(null); controller.setStoryDraft(null) })
      expect(navigate).toHaveBeenCalledTimes(1)
      expect(navigate).toHaveBeenCalledWith(-1)
      expect(controller.storyDraft).toEqual(draft)
      await act(async () => root.render(<MemoryRouter><StoryNavigationContext.Provider value={{location:background,navigate}}><Probe/></StoryNavigationContext.Provider></MemoryRouter>))
      expect(controller.storyDraft).toBeNull()
    } finally { await act(async () => root.unmount()) }
  })
  it('rejects invalid background routes', () => {
    const location = {pathname:'/stories/create',search:'',hash:'',key:'open',state:{storyCreationBackground:{pathname:'//evil.test',search:'',hash:'',key:'before'}}}
    expect(storyCreationBackground(location)).toBeUndefined()
  })
})
