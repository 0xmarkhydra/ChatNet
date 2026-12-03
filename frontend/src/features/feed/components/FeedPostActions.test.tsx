// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import FeedPostActions from './FeedPostActions'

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
    await act(async () => complete(new Response(JSON.stringify({ error: 'Failed' }), { status: 500 })))
    expect(button.getAttribute('aria-pressed')).toBe('false')
    expect(button.disabled).toBe(false)
    expect(onUpdated).not.toHaveBeenCalled()
    expect(onFeedback).toHaveBeenCalledWith('Failed', 'error')
  })

})