// @vitest-environment jsdom
import { act, useEffect, useRef, useState } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import type { Post } from '../types'
import { usePostReactions } from './usePostReactions'

const mocks = vi.hoisted(() => ({
  request: vi.fn(),
  notice: vi.fn(),
  sessionId: 'session-a',
  sessionRef: { current: { sessionId: 'session-a' } },
}))
vi.mock('../../../shared/context/ApiContext', () => ({
  useApi: () => ({ apiFetch: mocks.request }),
}))
vi.mock('../../../shared/context/SessionContext', () => ({
  useSession: () => ({
    session: { sessionId: mocks.sessionId },
    sessionRef: mocks.sessionRef,
  }),
}))
vi.mock('../../../shared/context/NoticeContext', () => ({
  useNotice: () => ({ setNotice: mocks.notice }),
}))
vi.mock('@/shared/i18n/locale', () => ({
  useUiTranslation: () => (key: string) => key,
}))

const post = {
  id: 49, author: 'alice', content: 'Test', createdAt: '2026-12-04T10:00:00Z',
  liked: false, likes: 1, myReaction: '', comments: [],
} as Post

let host: HTMLDivElement
let root: Root
let react!: (post: Post, emoji?: string) => Promise<void>
const resetAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT

function Harness() {
  const [posts, setPosts] = useState<Post[]>([post])
  const [, setSavedPosts] = useState<Post[]>([post])
  const [, setProfilePosts] = useState<Post[]>([post])
  const [, setLikePreviews] = useState<Record<number, boolean>>({})
  const actionLocks = useRef(new Set<string>())
  const feedRevisionRef = useRef(0)
  const followingFeed = { patchPost: vi.fn() }
  const postSearch = { patchPost: vi.fn() }
  const action = usePostReactions({
    actionLocks, feedRevisionRef, followingFeed, postSearch,
    patchRoutedPost: vi.fn(), refreshPosts: vi.fn(async () => {}),
    setLikePreviews, setPosts, setSavedPosts, setProfilePosts,
  }).like
  useEffect(() => { react = action }, [action])
  return <output>{posts[0].liked ? 'liked' : 'not-liked'}:{posts[0].likes}</output>
}

beforeEach(() => {
  (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  mocks.request.mockReset()
  mocks.notice.mockReset()
  mocks.sessionId = 'session-a'
  mocks.sessionRef.current.sessionId = 'session-a'
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})

afterEach(async () => {
  await act(async () => root.unmount())
  host.parentNode?.removeChild(host);
  (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = resetAct
})

describe('Feed reaction shared mutation engine', () => {
  it('applies the confirmed reaction to the feed cache without duplicate POSTs', async () => {
    let finish!: (value: Response) => void
    mocks.request.mockImplementation(() => new Promise<Response>(resolve => { finish = resolve }))
    await act(async () => root.render(<Harness />))
    let pending!: Promise<void>
    act(() => { pending = react(post) })
    expect(mocks.request).toHaveBeenCalledOnce()
    expect(mocks.request.mock.calls[0][0]).toBe('/api/posts/49/like')
    await act(async () => {
      finish(Response.json({ ...post, liked: true, likes: 2, myReaction: '👍' }))
      await pending
    })
    expect(host.textContent).toBe('liked:2')
    expect(mocks.request).toHaveBeenCalledOnce()
  })

  it('after lost toggle ACK, performs GET reconciliation rather than replaying POST', async () => {
    let fail!: (reason: Error) => void
    const pendingPost = new Promise<Response>((_, reject) => { fail = reject })
    mocks.request.mockImplementation((url: string, options?: RequestInit) => {
      if (options?.method === 'POST') return pendingPost
      return Promise.resolve(Response.json({ ...post, liked: true, likes: 2, myReaction: '👍' }))
    })
    await act(async () => root.render(<Harness />))
    let pending!: Promise<void>
    act(() => { pending = react(post) })
    await act(async () => {
      fail(new TypeError('ACK lost after commit'))
      await pending
    })
    expect(host.textContent).toBe('liked:2')
    expect(mocks.request.mock.calls.filter(([, options]) => (options as RequestInit | undefined)?.method === 'POST')).toHaveLength(1)
    expect(mocks.request.mock.calls.filter(([url]) => String(url).includes('?comments=none'))).toHaveLength(1)
    expect(mocks.notice).toHaveBeenCalledWith('feed.reactionVerified', 'success')
  })
})