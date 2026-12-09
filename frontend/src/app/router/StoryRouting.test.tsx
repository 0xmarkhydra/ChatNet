// @vitest-environment jsdom
import { act, useState, useContext } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, Outlet, Route, Routes, useLocation, useNavigate } from 'react-router-dom'
import { describe, expect, it, vi } from 'vitest'
import { highlightFromPath, storyBackground, storyIdFromPath, StoryNavigationContext, useStoryViewerRoute } from '../../features/feed/hooks/useStoryViewerRoute'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
describe('story URL navigation', () => {
  it('rejects malformed IDs and decodes a highlight owner', () => {
    for (const path of ['/stories/0', '/stories/-1', '/stories/create', '/stories/9007199254740992', '/stories/1/more']) expect(storyIdFromPath(path)).toBeNull()
    expect(storyIdFromPath('/stories/42')).toBe(42)
    expect(highlightFromPath('/stories/highlights/alice/42')).toEqual({ username: 'alice', id: 42 })
    expect(highlightFromPath('/stories/highlights/%2F/42')).toBeNull()
  })

  for (const initial of ['/', '/profile']) {
    it('keeps background DOM and replaces history from ' + initial, async () => {
      const container = document.createElement('div')
      document.body.append(container)
      const root = createRoot(container)
      function Page() {
        const [count, setCount] = useState(0)
        return <div data-page><button onClick={() => setCount(n => n+1)}>{count}</button></div>
      }
      function Shell() {
        const { activeStoryId, setActiveStoryId } = useStoryViewerRoute()
        const { navigate, location } = useStoryNavigation()
        return <><Outlet /><output>{location.pathname}</output><span data-id>{activeStoryId}</span>
          <button onClick={() => setActiveStoryId(42)}>Open</button>
          <button onClick={() => setActiveStoryId(43)}>Next</button>
          <button onClick={() => setActiveStoryId(null)}>Close</button>
          <button onClick={() => navigate(-1)}>Back</button>
          <button onClick={() => navigate(1)}>Forward</button></>
      }
      function Tree() {
        const location = useLocation()
        const navigate = useNavigate()
        return <StoryNavigationContext.Provider value={{location,navigate}}><Routes location={storyBackground(location) ?? location}><Route path="/" element={<Shell />}><Route index element={<Page />} /><Route path="profile" element={<Page />} /><Route path="stories/:id" element={<Page />} /></Route></Routes></StoryNavigationContext.Provider>
      }
      const click = async (label: string) => {
        const button = [...container.querySelectorAll('button')].find(node => node.textContent === label)
        expect(button).toBeDefined()
        await act(async () => button!.click())
      }
      try {
        await act(async () => root.render(<MemoryRouter initialEntries={[initial]}><Tree /></MemoryRouter>))
        const original = container.querySelector<HTMLElement>('[data-page]')!
        original.scrollTop = 240
        await click('0')
        await click('Open')
        expect(container.querySelector('output')?.textContent).toBe('/stories/42')
        expect(container.querySelector('[data-id]')?.textContent).toBe('42')
        await click('Next')
        expect(container.querySelector('output')?.textContent).toBe('/stories/43')
        await click('Back')
        expect(container.querySelector('output')?.textContent).toBe(initial)
        await click('Forward')
        expect(container.querySelector('[data-id]')?.textContent).toBe('43')
        await click('Close')
        expect(container.querySelector('output')?.textContent).toBe(initial)
        expect(container.querySelector('[data-page]')).toBe(original)
        expect(original.scrollTop).toBe(240)
        expect(original.textContent).toBe('1')
      } finally {
        await act(async () => root.unmount())
        container.remove()
      }
    })
  }

  it('distinguishes Chat Reply Card navigation from ordinary Story navigation', async () => {
    const container = document.createElement('div')
    const root = createRoot(container)
    function Shell() {
      const { activeStoryId, isStoryReply, openStoryReply, setActiveStoryId } = useStoryViewerRoute()
      const navigate = useNavigate()
      return <><output>{activeStoryId ?? 'closed'}:{String(isStoryReply)}</output>
        <button onClick={() => openStoryReply(42)}>Reply Card</button>
        <button onClick={() => setActiveStoryId(42)}>Normal Story</button>
        <button onClick={() => navigate(-1)}>Back</button>
        <button onClick={() => navigate(1)}>Forward</button></>
    }
    const click = async (label: string) => {
      const button = [...container.querySelectorAll('button')].find(node => node.textContent === label)!
      await act(async () => button.click())
    }
    try {
      await act(async () => root.render(<MemoryRouter initialEntries={['/chat/12']}><Shell /></MemoryRouter>))
      await click('Reply Card')
      expect(container.querySelector('output')?.textContent).toBe('42:true')
      await click('Back')
      expect(container.querySelector('output')?.textContent).toBe('closed:false')
      await click('Forward')
      expect(container.querySelector('output')?.textContent).toBe('42:true')
      await click('Back')
      await click('Normal Story')
      expect(container.querySelector('output')?.textContent).toBe('42:false')
    } finally { await act(async () => root.unmount()) }
  })

  it('restores a direct URL and closes to Feed without relying on history', async () => {
    const container = document.createElement('div')
    const root = createRoot(container)
    function Shell() {
      const {activeStoryId,setActiveStoryId} = useStoryViewerRoute()
      return <button onClick={() => setActiveStoryId(null)}>{activeStoryId ?? 'closed'}</button>
    }
    try {
      await act(async () => root.render(<MemoryRouter initialEntries={['/stories/99']}><Shell /></MemoryRouter>))
      expect(container.textContent).toBe('99')
      await act(async () => container.querySelector('button')!.click())
      expect(container.textContent).toBe('closed')
    } finally { await act(async () => root.unmount()) }
  })
})
function useStoryNavigation() { return useContext(StoryNavigationContext)! }