// @vitest-environment jsdom
import { act, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, Outlet, Route, Routes, useLocation } from 'react-router-dom'
import { describe, expect, it, vi } from 'vitest'
import { PostMediaRouteProvider, useOpenPostMedia, usePostMediaRoute } from '../../features/feed/components/PostMediaRouteProvider'
import type { Post } from '../../features/feed/types'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

describe('post media background routing', () => {
  it('keeps the same feed DOM and scroll offset through open and close', async () => {
    const container = document.createElement('div')
    document.body.append(container)
    const root = createRoot(container)
    const mounted = vi.fn()
    const unmounted = vi.fn()
    const post = { id: 42, author: 'alice' } as Post

    function Feed() {
      const open = useOpenPostMedia()
      const [count, setCount] = useState(0)
      useEffect(() => { mounted(); return () => { unmounted() } }, [])
      return <div data-feed><button onClick={() => setCount(n => n + 1)}>{count}</button><button onClick={() => open(post, 0)}>Open photo</button></div>
    }

    function Shell() {
      const { close, routePostId } = usePostMediaRoute()
      return <><Outlet />{routePostId !== null && <button onClick={close}>Close photo</button>}</>
    }

    function Tree() {
      const { background } = usePostMediaRoute()
      const location = useLocation()
      return <Routes location={background ?? location}><Route path="/" element={<Shell />}><Route index element={<Feed />} /><Route path=":username/post/:postId/media" element={<div>Detail</div>} /></Route></Routes>
    }

    const click = async (label: string) => {
      const button = Array.from(container.querySelectorAll('button')).find(node => node.textContent === label)
      expect(button).toBeDefined()
      await act(async () => { button!.click() })
    }

    try {
      await act(async () => root.render(<MemoryRouter initialEntries={['/']}><PostMediaRouteProvider><Tree /></PostMediaRouteProvider></MemoryRouter>))
      const original = container.querySelector<HTMLElement>('[data-feed]')!
      original.scrollTop = 240
      await click('0')
      await click('Open photo')
      expect(container.querySelector('[data-feed]')).toBe(original)
      await click('Close photo')
      expect(container.querySelector('[data-feed]')).toBe(original)
      expect(original.scrollTop).toBe(240)
      expect(original.textContent).toContain('1')
      expect(mounted).toHaveBeenCalledTimes(1)
      expect(unmounted).not.toHaveBeenCalled()
    } finally {
      await act(async () => root.unmount())
      container.remove()
    }
  })
})