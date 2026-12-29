// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import FeedPostActions from './FeedPostActions'
import { SessionContext } from '@/shared/context/SessionContext'
import { createUiTranslator } from '@/shared/i18n/locale'

const post = { id: 42, author: 'alice', content: 'Bài viết', visibility: 'friends' } as const

describe('feed post sharing', () => {
  let host: HTMLDivElement
  let root: ReturnType<typeof createRoot>
  const writeText = vi.fn(async (_url: string) => {})
  const share = vi.fn(async (_data: ShareData) => {})
  const onFeedback = vi.fn()

  beforeEach(() => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    vi.clearAllMocks()
    vi.stubGlobal('navigator', { clipboard: { writeText }, share })
    window.history.replaceState(null, '', '/feed/posts/88?tab=feed&post=88&invite=other#comments')
    host = document.createElement('div')
    document.body.append(host)
    root = createRoot(host)
  })

  afterEach(() => {
    act(() => root.unmount())
    host.remove()
    window.history.replaceState(null, '', '/')
    vi.unstubAllGlobals()
  })

  async function click(query: string, byText = false) {
    const button = Array.from(document.querySelectorAll('button')).find(item =>
      (byText ? item.textContent?.trim() : item.getAttribute('aria-label')) === query,
    )
    if (!button) throw new Error(`Missing button ${query}`)
    await act(async () => { button.click() })
  }

  function renderPostMenu() {
    act(() => root.render(<FeedPostActions post={post} mine={false} request={vi.fn()}
      onUpdated={vi.fn()} onDeleted={vi.fn()} onFeedback={onFeedback} />))
  }

  it('shares the exact selected post without copying unrelated query or fragment state', async () => {
    renderPostMenu()
    await click('Tùy chọn bài viết')
    await click('Chia sẻ bài viết', true)
    expect(share).toHaveBeenCalledWith({
      title: 'Bài viết ChatNet',
      url: `${window.location.origin}/alice/post/42?ref=share`,
    })
    expect(writeText).not.toHaveBeenCalled()
  })

  it('copies the same permalink from the post menu even if native share is available', async () => {
    act(() => root.render(
      <FeedPostActions post={post} mine={false} request={vi.fn()} onUpdated={vi.fn()}
        onDeleted={vi.fn()} onFeedback={onFeedback} />,
    ))
    await click('Tùy chọn bài viết')
    await click('Sao chép liên kết', true)
    expect(writeText).toHaveBeenCalledWith(`${window.location.origin}/alice/post/42?ref=share`)
    expect(share).not.toHaveBeenCalled()
    expect(onFeedback).toHaveBeenCalledWith('Đã sao chép liên kết bài viết.', 'success')
  })

  it('copies the permalink from the external share action when native share is unavailable', async () => {
    vi.stubGlobal('navigator', { clipboard: { writeText } })
    renderPostMenu()
    await click('Tùy chọn bài viết')
    await click('Chia sẻ bài viết', true)
    expect(writeText).toHaveBeenCalledWith(`${window.location.origin}/alice/post/42?ref=share`)
  })

  it('opens the collection picker from the post menu and keeps the ordinary bookmark independent', async () => {
    const t = createUiTranslator('vi')
    const session = { token: 'mock', sessionId: 'feed-collection', user: { id: 1, email: '', username: 'owner', displayName: 'Owner' } }
    const request = vi.fn(async (path: string, init?: RequestInit) => {
      if (path === '/api/feed/travel/passports/owner/collections') return Response.json({ collections: [{ id: 'board', title: 'Travel board', shared: false }], nextCursor: null })
      if (path.endsWith('/board/items')) return Response.json({ items: [], nextCursor: null })
      if (init?.method === 'PUT') return new Response(null, { status: 204 })
      throw Error(path)
    })
    const onUpdated = vi.fn()
    act(() => root.render(<SessionContext.Provider value={{ session, sessionRef: { current: session } }}>
      <FeedPostActions post={post} mine={false} request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback}/>
    </SessionContext.Provider>))
    await click(t('feed.postOptions'))
    await click(t('profile.boardSaveTo'), true)
    expect(document.querySelector('[role="dialog"]')?.textContent).toContain('Travel board')
    const board = [...document.querySelectorAll('button')].find(b => b.textContent?.includes('Travel board'))!
    await act(async () => board.click())
    expect(request.mock.calls.filter(([,init]) => init?.method === 'PUT')).toHaveLength(1)
    expect(request.mock.calls.some(([path]) => path.endsWith('/save'))).toBe(false)
    expect(onUpdated).not.toHaveBeenCalled()
    expect(onFeedback).toHaveBeenCalledWith(t('profile.boardSavedOk'), 'success')
  })

  it('previews save immediately and commits the server-confirmed state', async () => {
    let complete!: (response: Response) => void
    const request = vi.fn(() => new Promise<Response>(resolve => { complete = resolve }))
    const onUpdated = vi.fn()
    act(() => root.render(<FeedPostActions post={{ ...post, saved: false }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />))
    const button = host.querySelector<HTMLButtonElement>('button')!
    expect(button.getAttribute('aria-pressed')).toBe('false')
    act(() => button.click())
    expect(button.getAttribute('aria-pressed')).toBe('true')
    expect(button.disabled).toBe(true)
    act(() => button.click())
    expect(request).toHaveBeenCalledTimes(1)
    await act(async () => complete(new Response(JSON.stringify({ ...post, saved: true }), { status: 200 })))
    expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({ id: 42, saved: true }))
    expect(onFeedback).toHaveBeenCalledWith('Đã lưu bài viết.', 'success')
  })

  it('rolls back an optimistic save when the server rejects the toggle', async () => {
    let complete!: (response: Response) => void
    const request = vi.fn(() => new Promise<Response>(resolve => { complete = resolve }))
    const onUpdated = vi.fn()
    act(() => root.render(<FeedPostActions post={{ ...post, saved: false }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />))
    const button = host.querySelector<HTMLButtonElement>('button')!
    act(() => button.click())
    expect(button.getAttribute('aria-pressed')).toBe('true')
    await act(async () => complete(new Response(JSON.stringify({ error: 'Failed' }), { status: 400 })))
    expect(button.getAttribute('aria-pressed')).toBe('false')
    expect(button.disabled).toBe(false)
    expect(onUpdated).not.toHaveBeenCalled()
    expect(onFeedback).toHaveBeenCalledWith('Failed', 'error')
  })


  it('reconciles a lost ACK with GET and never retries the save toggle', async () => {
    let finish!: (response: Response) => void
    const request = vi.fn((path: string) => path.includes('?comments=none')
      ? Promise.resolve(new Response(JSON.stringify({ ...post, liked: false, likes: 0, saved: true }), { status: 200 }))
      : new Promise<Response>(resolve => { finish = resolve }))
    const onUpdated = vi.fn()
    act(() => root.render(<FeedPostActions post={{ ...post, saved: false }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />))
    const button = host.querySelector<HTMLButtonElement>('button')!
    act(() => button.click())
    expect(button.getAttribute('aria-pressed')).toBe('true')
    await act(async () => finish(new Response(JSON.stringify({ error: 'gateway timeout' }), { status: 503 })))
    expect(request).toHaveBeenCalledTimes(2)
    expect(request.mock.calls.filter(([path]) => path.endsWith('/save'))).toHaveLength(1)
    expect(request).toHaveBeenCalledWith('/api/posts/42?comments=none', expect.objectContaining({ cache: 'no-store' }))
    expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({ id: 42, saved: true }))
    expect(onFeedback).toHaveBeenCalledWith('Đã xác minh trạng thái lưu bài viết từ máy chủ.', 'success')
  })

  it('keeps newer post props while reconciling saved state from an older server snapshot', async () => {
    let finish!: (response: Response) => void
    const request = vi.fn((path: string) => path.includes('?comments=none')
      ? Promise.resolve(Response.json({ ...post, liked: false, likes: 0, saved: true, content: 'Old server snapshot' }))
      : new Promise<Response>(resolve => { finish = resolve }))
    const onUpdated = vi.fn()
    const render = (content: string) => root.render(
      <FeedPostActions post={{ ...post, content, saved: false }} mine={false}
        saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />,
    )
    act(() => render('Initial'))
    const button = host.querySelector<HTMLButtonElement>('button')!
    act(() => button.click())
    act(() => render('Newer local content'))
    await act(async () => finish(Response.json({ error: 'gateway timeout' }, { status: 503 })))
    expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({
      id: 42, saved: true, content: 'Newer local content',
    }))
    expect(request.mock.calls.filter(([path]) => path.endsWith('/save'))).toHaveLength(1)
  })

  it('preserves newer saved props after a definitive rejection without claiming success', async () => {
    let complete!: (response: Response) => void
    const request = vi.fn(() => new Promise<Response>(resolve => { complete = resolve }))
    const onUpdated = vi.fn()
    const render = (saved: boolean) => root.render(<FeedPostActions post={{ ...post, saved }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />)
    act(() => render(false))
    const button = host.querySelector<HTMLButtonElement>('button')!
    act(() => button.click())
    act(() => render(true))
    await act(async () => complete(Response.json({ error: 'Rejected' }, { status: 400 })))
    expect(button.getAttribute('aria-pressed')).toBe('true')
    expect(button.disabled).toBe(false)
    expect(onUpdated).not.toHaveBeenCalled()
    expect(request).toHaveBeenCalledTimes(1)
    expect(onFeedback).toHaveBeenCalledExactlyOnceWith('Rejected', 'error')
  })

  it('does not claim success or resend a save when its reconciliation read also fails', async () => {
    const request = vi.fn(async (path: string) => path.includes('?comments=none')
      ? Promise.reject(new Error('offline during reconciliation'))
      : Response.json({ error: 'gateway timeout' }, { status: 503 }))
    const onUpdated = vi.fn()
    act(() => root.render(<FeedPostActions post={{ ...post, saved: false }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />))
    const button = host.querySelector<HTMLButtonElement>('button')!
    await act(async () => button.click())
    expect(button.getAttribute('aria-pressed')).toBe('false')
    expect(button.disabled).toBe(false)
    expect(request).toHaveBeenCalledTimes(2)
    expect(request.mock.calls.filter(([path]) => path.endsWith('/save'))).toHaveLength(1)
    expect(request.mock.calls.filter(([path]) => path.includes('?comments=none'))).toHaveLength(1)
    expect(onUpdated).not.toHaveBeenCalled()
    expect(onFeedback).toHaveBeenCalledExactlyOnceWith('gateway timeout', 'error')
  })

  it('does not claim success when reconciliation shows the toggle never took effect', async () => {
    let finish!: (response: Response) => void
    const request = vi.fn((path: string) => path.includes('?comments=none')
      ? Promise.resolve(Response.json({ ...post, liked: false, likes: 0, saved: false }))
      : new Promise<Response>(resolve => { finish = resolve }))
    const onUpdated = vi.fn()
    act(() => root.render(<FeedPostActions post={{ ...post, saved: false }} mine={false}
      saveOnly request={request} onUpdated={onUpdated} onDeleted={vi.fn()} onFeedback={onFeedback} />))
    const button = host.querySelector<HTMLButtonElement>('button')!
    act(() => button.click())
    await act(async () => finish(Response.json({ error: 'gateway timeout' }, { status: 503 })))
    expect(button.getAttribute('aria-pressed')).toBe('false')
    expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({ saved: false }))
    expect(onFeedback).toHaveBeenCalledWith('Máy chủ chưa xác nhận thay đổi lưu bài viết.', 'error')
    expect(request.mock.calls.filter(([path]) => path.endsWith('/save'))).toHaveLength(1)
  })

})