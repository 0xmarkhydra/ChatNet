// @vitest-environment jsdom
import { afterEach, describe, expect, it } from 'vitest'
import { act, useLayoutEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { useFollowingPosts } from '../src/features/feed/hooks/useFollowingPosts'
import { FEED_PAGE_SIZE, type Post } from '../src/features/feed/types'

afterEach(() => { document.body.innerHTML = '' })

describe('following posts lifecycle', () => {
  it('releases paging after an invalid response and recomputes the cursor on refresh', async () => {
    const env = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const oldAct = env.IS_REACT_ACT_ENVIRONMENT
    env.IS_REACT_ACT_ENVIRONMENT = true
    const root = createRoot(document.createElement('div'))
    const first = Array.from({ length: FEED_PAGE_SIZE }, (_, i) => ({ id: 100 - i }))
    const pages = [first, { invalid: true }, [{ id: 50 }], first]
    const request = async () => new Response(JSON.stringify(pages.shift()), { status: 200 })
    let state!: ReturnType<typeof useFollowingPosts>
    function Probe() {
      const current = useFollowingPosts({ sessionId: 'A', enabled: true, request })
      useLayoutEffect(() => { state = current })
      return null
    }
    try {
      await act(async () => root.render(<Probe />))
      expect(state.hasMore).toBe(true)
      await act(async () => state.loadMore())
      expect(state.loadingMore).toBe(false)
      expect(state.error).not.toBe('')
      expect(state.posts).toEqual(first)
      await act(async () => state.loadMore())
      expect(state.hasMore).toBe(false)
      expect(state.posts).toHaveLength(FEED_PAGE_SIZE + 1)
      await act(async () => state.refresh())
      expect(state.posts).toEqual(first)
      expect(state.hasMore).toBe(true)
    } finally {
      await act(async () => root.unmount())
      env.IS_REACT_ACT_ENVIRONMENT = oldAct
    }
  })
  it('shows loading on first visit and refresh without leaking the previous result', async () => {
    const oldAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
    ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
    const container = document.createElement('div')
    document.body.append(container)
    const root = createRoot(container)
    const pending: Array<(response: Response) => void> = []
    const request = () => new Promise<Response>(resolve => { pending.push(resolve) })
    let current: ReturnType<typeof useFollowingPosts> | null = null
    function Probe({ sessionId }: { sessionId: string }) {
      const state = useFollowingPosts({ sessionId, enabled: true, request })
      useLayoutEffect(() => { current = state })
      return <p data-loading={state.loading}>{state.posts.map(post => post.id).join(',')}</p>
    }
    const deliver = async (index: number, id: number) => {
      await act(async () => {
        pending[index](new Response(JSON.stringify([{ id }]), { status: 200 }))
        await Promise.resolve()
        await Promise.resolve()
      })
    }
    try {
      await act(async () => root.render(<Probe sessionId="A" />))
      expect(container.textContent).toBe('')
      expect(current?.loading).toBe(true)
      expect(pending).toHaveLength(1)
      await deliver(0, 1)
      expect(container.textContent).toBe('1')
      expect(current?.loading).toBe(false)
      await act(async () => current?.refresh())
      expect(container.textContent).toBe('1')
      expect(current?.loading).toBe(true)
      expect(pending).toHaveLength(2)
      await deliver(1, 2)
      expect(current?.posts.map((post: Post) => post.id)).toEqual([2])
      await act(async () => root.render(<Probe sessionId="B" />))
      expect(container.textContent).toBe('')
      expect(current?.loading).toBe(true)
      await deliver(2, 3)
      expect(current?.posts.map((post: Post) => post.id)).toEqual([3])
    } finally {
      await act(async () => root.unmount())
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = oldAct
    }
  })
})