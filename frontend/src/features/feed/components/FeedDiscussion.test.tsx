// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { FeedDiscussion, FeedText } from './FeedDiscussion'

afterEach(() => vi.unstubAllGlobals())

it('opens profiles by username for a comment and its reply, without linking an unavailable author', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class {
    observe() {}
    disconnect() {}
  })
  const container = document.createElement('div')
  const root = createRoot(container)
  const onAuthorOpen = vi.fn()
  const noop = async () => {}
  const createdAt = '2026-11-17T08:00:00Z'
  const click = (name: string) => {
    const button = [...container.querySelectorAll('button')].find(item => item.textContent === name)
    if (!button) throw new Error(`Missing button: ${name}`)
    act(() => button.click())
  }

  try {
    act(() => root.render(
      <FeedDiscussion
        api="" token="" target="" currentUser="me" variant="post-page"
        comments={[
          { id: 1, author: 'alice', authorDisplayName: 'Alice Nguyen', content: 'Bình luận', createdAt },
          { id: 2, parentId: 1, author: 'bob', authorDisplayName: 'Bob Le', content: 'Phản hồi', createdAt },
          { id: 3, author: '', content: 'Bình luận cũ', createdAt },
        ]}
        editor={{ drafts: {}, replyTo: null }}
        updateEditor={vi.fn()}
        submit={noop} onEdit={noop} onDelete={noop} onReport={noop}
        onAuthorOpen={onAuthorOpen}
      />,
    ))

    click('Alice Nguyen')
    click('Xem 1 phản hồi')
    click('Bob Le')
    expect(onAuthorOpen.mock.calls).toEqual([['alice'], ['bob']])
    expect(container.textContent).toContain('Người dùng')
    expect([...container.querySelectorAll('button')].some(item => item.textContent === 'Người dùng')).toBe(false)
  } finally {
    act(() => root.unmount())
  }
})

it('keeps a direct comment composer visible without rendering the comment thread', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class {
    observe() {}
    disconnect() {}
  })
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}

  try {
    act(() => root.render(
      <FeedDiscussion
        api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
        comments={[{ id: 1, author: 'alice', content: 'Existing comment', createdAt: '2026-11-17T08:00:00Z' }]}
        editor={{ drafts: {}, replyTo: null }}
        updateEditor={vi.fn()}
        submit={noop} onEdit={noop} onDelete={noop} onReport={noop}
        onAuthorOpen={vi.fn()}
      />,
    ))

    expect(container.querySelector('.feed-comment-threads')).toBeNull()
    expect(container.textContent).not.toContain('Existing comment')
    expect(container.querySelector('textarea[aria-label="Viết bình luận"]')).not.toBeNull()
    const avatar = container.querySelector('.feed-comment-composer-avatar')
    const textarea = container.querySelector('textarea')
    expect(avatar).not.toBeNull()
    expect(avatar?.parentElement).toBe(textarea?.parentElement?.parentElement)
  } finally {
    act(() => root.unmount())
  }
})

function stubVisibleTranslation() {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class {
    callback: (entries: { isIntersecting: boolean }[]) => void
    constructor(callback: (entries: { isIntersecting: boolean }[]) => void) { this.callback = callback }
    observe() { this.callback([{ isIntersecting: true }]) }
    disconnect() {}
  })
}
const translated = (text: string) => ({ ok: true, json: async () => ({ translatedText: text }) })

it('translates both instances of the same text, reusing the cache on a retry', async () => {
  vi.useFakeTimers()
  stubVisibleTranslation()
  const fetchMock = vi.fn()
    .mockResolvedValueOnce(translated('Shared translation'))
    .mockResolvedValue({ ok: false })
  vi.stubGlobal('fetch', fetchMock)
  const container = document.createElement('div')
  const root = createRoot(container)
  const view = () => [...container.querySelectorAll('.feed-text p')].map(item => item.textContent)

  try {
    await act(async () => root.render(<>
      <FeedText text="Văn bản dùng chung" api="" token="t" target="en" />
      <FeedText text="Văn bản dùng chung" api="" token="t" target="en" />
    </>))
    expect(view()).toEqual(['Shared translation', 'Văn bản dùng chung'])
    await act(async () => { await vi.advanceTimersByTimeAsync(2000) })
    expect(view()).toEqual(['Shared translation', 'Shared translation'])
    expect(fetchMock).toHaveBeenCalledTimes(2)
    expect(container.textContent).not.toContain('Chưa dịch được')
  } finally {
    act(() => root.unmount())
    vi.useRealTimers()
  }
})

it('never shows the previous translation or its toggle state after the text changes', async () => {
  stubVisibleTranslation()
  let finish: ((value: unknown) => void) | undefined
  const fetchMock = vi.fn()
    .mockResolvedValueOnce(translated('First translation'))
    .mockImplementationOnce(() => new Promise(resolve => { finish = resolve }))
  vi.stubGlobal('fetch', fetchMock)
  const container = document.createElement('div')
  const root = createRoot(container)
  const render = (text: string) => act(async () => root.render(<FeedText text={text} api="" token="t" target="en" />))
  const shown = () => container.querySelector('.feed-text p')?.textContent
  const toggle = () => container.querySelector<HTMLButtonElement>('.feed-text-toggle')

  try {
    await render('Đoạn thứ nhất')
    expect(shown()).toBe('First translation')
    act(() => toggle()!.click())
    expect(shown()).toBe('Đoạn thứ nhất')

    await render('Đoạn thứ hai')
    expect(shown()).toBe('Đoạn thứ hai')
    expect(toggle()).toBeNull()
    await act(async () => finish!(translated('Second translation')))
    expect(shown()).toBe('Second translation')
    expect(toggle()?.textContent).toBe('Xem bản gốc')

    await render('Đoạn thứ nhất')
    expect(shown()).toBe('First translation')
    expect(fetchMock).toHaveBeenCalledTimes(2)
  } finally {
    act(() => root.unmount())
  }
})

it('previews only the newest accepted friend root comment and keeps the reply and detail actions', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const onOpenPost = vi.fn()
  const updateEditor = vi.fn()
  const onLike = vi.fn(async () => {})
  const comments = [
    { id: 1, author: 'alice', content: 'Older friend comment', createdAt: '2026-11-17T08:00:00Z' },
    { id: 2, author: 'bob', content: 'Newest friend comment', createdAt: '2026-11-18T08:00:00Z' },
    { id: 3, author: 'stranger', content: 'Stranger comment', createdAt: '2026-11-19T08:00:00Z' },
    { id: 4, author: 'alice', parentId: 2, content: 'Nested reply', createdAt: '2026-11-20T08:00:00Z' },
    { id: 5, author: 'me', content: 'Own comment', createdAt: '2026-11-21T08:00:00Z' },
  ]
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
      friendUsernames={new Set(['alice', 'bob'])} onOpenPost={onOpenPost} comments={comments}
      editor={{ drafts: {}, replyTo: null }} updateEditor={updateEditor} submit={noop} onEdit={noop} onDelete={noop} onReport={noop}
      onAuthorOpen={vi.fn()} onLike={onLike} />))
    const preview = container.querySelector('[data-slot="friend-comment-preview"]')!
    expect(preview.textContent).toContain('Newest friend comment')
    expect(preview.textContent).not.toContain('Older friend comment')
    expect(preview.textContent).not.toContain('Stranger comment')
    expect(preview.textContent).not.toContain('Nested reply')
    expect(preview.textContent).not.toContain('Own comment')
    expect(preview.textContent).toContain('Xem thêm bình luận')
    expect(preview.textContent).toContain('Xem 1 câu trả lời')
    const buttons = Array.from(preview.querySelectorAll('button'))
    act(() => buttons[0].click())
    expect(onOpenPost).toHaveBeenCalledTimes(1)
    act(() => buttons.find(button => button.textContent === 'Xem 1 câu trả lời')!.click())
    expect(onOpenPost).toHaveBeenCalledTimes(1)
    expect(preview.textContent).toContain('Nested reply')
    const collapse = Array.from(preview.querySelectorAll('button')).find(button => button.textContent === 'Ẩn 1 câu trả lời')!
    expect(collapse.getAttribute('aria-expanded')).toBe('true')
    act(() => collapse.click())
    expect(preview.textContent).not.toContain('Nested reply')
    act(() => buttons.find(button => button.getAttribute('aria-pressed') === 'false')!.click())
    expect(onLike).toHaveBeenCalledWith(2, true)
    act(() => buttons.find(button => button.textContent === 'Trả lời')!.click())
    expect(updateEditor).toHaveBeenCalledWith({ drafts: {}, replyTo: comments[1] })
  } finally { act(() => root.unmount()) }
})