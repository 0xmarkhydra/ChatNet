// @vitest-environment jsdom
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import { CommentComposerTarget } from './commentComposerTarget'
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { FeedDiscussion, FeedText, type DiscussionDraft } from './FeedDiscussion'
import * as commentThreads from '../utils/commentThreads'
import type { CommentSortOrder, FeedComment } from '../types'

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
    expect(avatar?.parentElement).toBe(textarea?.closest('.feed-comment-compose'))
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
    expect(onOpenPost).toHaveBeenLastCalledWith(2)
    expect(preview.textContent).not.toContain('Nested reply')
    act(() => buttons.find(button => button.getAttribute('aria-pressed') === 'false')!.click())
    expect(onLike).toHaveBeenCalledWith(2, true)
    act(() => buttons.find(button => button.textContent === 'Trả lời')!.click())
    expect(updateEditor).toHaveBeenCalledWith({ drafts: {}, replyTo: comments[1] })
  } finally { act(() => root.unmount()) }
})

it('shows pending own comments above the inline composer, then the confirmed comment without duplication', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  const pending = { id: -1, author: 'me', authorDisplayName: 'My Name', content: 'New comment', createdAt: '2026-11-30T10:00:00Z' }
  const confirmed = { ...pending, id: 9 }
  const render = (comments: typeof confirmed[], sending?: typeof pending) => act(() => root.render(
    <FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
      comments={comments} pending={sending} editor={{ drafts: {}, replyTo: null, sending: Boolean(sending) }}
      updateEditor={vi.fn()} submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />
  ))
  try {
    render([], pending)
    const row = container.querySelector('[data-slot="pending-comment"]')!
    expect(row.textContent).toContain('New comment')
    expect(row.textContent).toContain('Đang đăng...')
    expect(row.compareDocumentPosition(container.querySelector('form')!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    render([confirmed], pending)
    expect(container.querySelector('[data-slot="pending-comment"]')).toBeNull()
    expect(container.querySelector('[data-slot="own-comment-preview"]')?.textContent).toContain('New comment')
    render([confirmed])
    expect(container.querySelectorAll('[data-slot="own-comment-preview"] li')).toHaveLength(1)
    expect(container.textContent).not.toContain('Đang đăng...')
  } finally { act(() => root.unmount()) }
})

it('places the reply editor immediately inside the selected comment and shows compact time beside the author', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  vi.spyOn(Date, 'now').mockReturnValue(Date.parse('2026-11-30T10:04:00Z'))
  const container = document.createElement('div')
  document.body.append(container)
  const root = createRoot(container)
  const comment = { id: 1, author: 'me', authorDisplayName: 'My Name', content: 'Comment', createdAt: '2026-11-30T10:00:00Z' }
  const noop = async () => {}
  const updateEditor = vi.fn()
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
      comments={[comment]} editor={{ drafts: {}, replyTo: comment }} updateEditor={updateEditor} submit={noop}
      onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />))
    const row = container.querySelector('[data-comment-id="1"]')!
    expect(row.querySelector('time')?.textContent).toBe('4 phút')
    expect(row.querySelector('time')?.parentElement?.textContent).toContain('My Name')
    const input = row.closest('[data-slot="comment-thread"]')!.querySelector<HTMLTextAreaElement>('[data-slot="reply-composer"] textarea')!
    expect(input.placeholder).toBe('Trả lời My Name...')
    expect(document.activeElement).toBe(input)
    expect(container.querySelectorAll('form')).toHaveLength(1)
    act(() => [...row.closest('[data-slot="comment-thread"]')!.querySelectorAll('button')].find(button => button.textContent === 'Hủy')!.click())
    expect(updateEditor).toHaveBeenCalledWith({ drafts: {}, replyTo: null })
  } finally { act(() => root.unmount()); container.remove(); vi.restoreAllMocks() }
})

it('initially shows one root and keeps pending and confirmed replies nested above their thread composer', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  const createdAt = '2026-11-30T10:00:00Z'
  const first = { id: 1, author: 'me', content: 'Other root', createdAt }
  const second = { id: 2, author: 'me', content: 'Selected root', createdAt }
  const reply = { id: 3, parentId: 2, author: 'me', content: 'Existing reply', createdAt }
  const pending = { id: -1, parentId: 2, author: 'me', content: 'New reply', createdAt }
  const confirmed = { ...pending, id: 4 }
  const onOpenPost = vi.fn()
  const render = (comments: import('./FeedDiscussion').FeedComment[], active: boolean, sending?: typeof pending) => act(() => root.render(
    <FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
      friendUsernames={new Set()} onOpenPost={onOpenPost} comments={comments} pending={sending}
      editor={{ drafts: {}, replyTo: active ? second : null, sending: Boolean(sending) }}
      updateEditor={vi.fn()} submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />
  ))
  try {
    render([first, second, reply], false)
    expect(container.querySelectorAll('[data-slot="comment-thread"]')).toHaveLength(1)
    expect(container.textContent).not.toContain('Other root')
    expect(container.textContent).not.toContain('Existing reply')
    expect(container.textContent).toContain('Xem thêm bình luận')
    expect(container.textContent).toContain('Xem 1 câu trả lời')
    render([first, second, reply], true, pending)
    const thread = container.querySelector('[data-root-id="2"]')!
    expect(thread.querySelector('[data-slot="comment-replies"]')?.textContent).toContain('Existing reply')
    const pendingRow = thread.querySelector('[data-slot="pending-comment"]')!
    expect(pendingRow.textContent).toContain('Đang đăng...')
    expect(pendingRow.compareDocumentPosition(thread.querySelector('form')!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    render([first, second, reply, confirmed], true)
    expect(thread.querySelector('[data-slot="pending-comment"]')).toBeNull()
    expect(thread.querySelector('[data-slot="comment-replies"]')?.textContent).toContain('New reply')
    expect(container.querySelectorAll('[data-slot="comment-thread"]')).toHaveLength(1)
  } finally { act(() => root.unmount()) }
})

it('keeps comment options immediately after the timestamp and reveals them on hover or focus', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  const comment = { id: 1, author: 'me', content: 'Comment', createdAt: '2026-11-30T10:00:00Z' }
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" showComments={false}
      comments={[comment]} editor={{ drafts: {}, replyTo: null }} updateEditor={vi.fn()} submit={noop}
      onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />))
    const row = container.querySelector('[data-comment-id="1"]')!
    const time = row.querySelector('time')!
    const menu = time.nextElementSibling!
    expect(menu.className).toContain('group-hover/comment:opacity-100')
    expect(menu.className).toContain('group-focus-within/comment:opacity-100')
    expect(menu.className).toContain('opacity-0')
    expect(row.querySelector('.feed-comment-actions .feed-comment-menu')).toBeNull()
    act(() => menu.querySelector('button')!.click())
    expect(menu.className).not.toContain('opacity-0')
    expect(menu.querySelector('button')?.getAttribute('aria-expanded')).toBe('true')
  } finally { act(() => root.unmount()) }
})

it('sends replies without automatic mentions, preserves drafts and links explicit saved mentions', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const container = document.createElement('div')
  document.body.append(container)
  const root = createRoot(container)
  const submit = vi.fn(async () => {})
  const open = vi.fn()
  const noop = async () => {}
  const createdAt = '2026-11-30T10:00:00Z'
  const parent = { id: 1, author: 'alice', authorDisplayName: 'Alice Nguyen', content: 'Hi', createdAt }
  const own = { id: 2, author: 'me', content: 'Own', createdAt }
  const saved = { id: 3, parentId: 1, author: 'bob', content: '@alice Thanks', createdAt }
  function Harness() {
    const [editor, updateEditor] = useState<DiscussionDraft>({ drafts: {}, replyTo: null })
    return <FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page"
      comments={[parent, own, saved]} editor={editor} updateEditor={updateEditor} submit={submit}
      onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={open} />
  }
  const reply = (id: number) => act(() => container.querySelector<HTMLButtonElement>(`[data-comment-id="${id}"] button[aria-label^="Trả lời"]`)!.click())
  const input = () => container.querySelector<HTMLTextAreaElement>('textarea')!
  const form = () => input().closest('form')!
  const change = (value: string) => act(() => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(input(), value)
    input().dispatchEvent(new Event('input', { bubbles: true }))
  })
  try {
    act(() => root.render(<Harness />))
    reply(1)
    expect(input().value).toBe('')
    expect(container.querySelector('[data-slot="reply-mention"]')).toBeNull()
    expect(input().selectionStart).toBe(0)
    expect(form().querySelector<HTMLButtonElement>('button[type="submit"]')!.disabled).toBe(true)
    change('Hello')
    reply(2)
    expect(input().value).toBe('')
    reply(1)
    expect(input().value).toBe('Hello')
    await act(async () => { form().dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })) })
    expect(submit).toHaveBeenCalledWith('Hello', 1)
    const mention = container.querySelector<HTMLButtonElement>('[data-comment-id="3"] .feed-text button')!
    expect(mention.textContent).toBe('Alice Nguyen')
    act(() => mention.click())
    expect(open).toHaveBeenCalledWith('alice')
  } finally { act(() => root.unmount()); container.remove() }
})

it('always shows the first reply, and reveals more only for threads with additional replies', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const target = document.createElement('div')
  document.body.append(host, target)
  const root = createRoot(host)
  const noop = async () => {}
  const createdAt = '2026-11-30T10:00:00Z'
  const parent = { id: 1, author: 'alice', content: 'Root', createdAt }
  const child = { id: 2, parentId: 1, author: 'bob', content: 'Reply', createdAt }
  const next = { id: 3, parentId: 2, author: 'alice', content: 'More reply', createdAt }
  function Harness({ multiple, serverReplyCount }: { multiple: boolean; serverReplyCount?: number }) {
    const [editor, updateEditor] = useState<DiscussionDraft>({ drafts: {}, replyTo: null })
    return <CommentComposerTarget.Provider value={target}>
      <FeedDiscussion api="" token="" target="" currentUser="me" postAuthor="bob" variant="post-page"
        comments={multiple ? [{ ...parent, replyCount: serverReplyCount }, child, next] : [parent, child]} editor={editor} updateEditor={updateEditor}
        submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />
    </CommentComposerTarget.Provider>
  }
  try {
    act(() => root.render(<Harness multiple={false} />))
    expect(host.querySelector('[data-slot="reply-connector"]')).not.toBeNull()
    expect(host.querySelector('[data-slot="comment-replies"]')?.textContent).toContain('Tác giả')
    expect(host.querySelector('[data-slot="reply-more"]')).toBeNull()
    act(() => root.render(<Harness multiple />))
    const replyCount = (id: number) => host.querySelector(`[data-comment-id="${id}"] button[aria-label^="Trả lời"] .comment-count`)
    expect(replyCount(1)?.textContent).toBe('1')
    expect(replyCount(2)?.textContent).toBe('1')
    act(() => root.render(<Harness multiple serverReplyCount={0} />))
    expect(replyCount(1)).toBeNull()
    expect(replyCount(2)?.textContent).toBe('1')
    const toggle = () => host.querySelector<HTMLButtonElement>('[data-slot="reply-more"]')!
    expect(toggle().textContent).toContain('Hiển thị câu trả lời')
    expect(host.querySelector('[data-comment-id="3"]')).toBeNull()
    act(() => toggle().click())
    expect(host.querySelector('[data-comment-id="3"]')).not.toBeNull()
    act(() => toggle().click())
    expect(host.querySelector('[data-comment-id="2"]')).not.toBeNull()
    expect(host.querySelector('[data-comment-id="3"]')).toBeNull()
    act(() => host.querySelector<HTMLButtonElement>('[data-comment-id="1"] button[aria-label^="Trả lời"]')!.click())
    expect(host.querySelector('[data-slot="reply-composer"]')).not.toBeNull()
    act(() => toggle().click())
    expect(host.querySelector('[data-slot="reply-composer"]')).not.toBeNull()
    expect(host.querySelector('[data-comment-id="2"]')).not.toBeNull()
  } finally { act(() => root.unmount()); host.remove(); target.remove() }
})

it('isolates optimistic hearts and rolls back only the failed comment during concurrent likes', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const noop = async () => {}
  const createdAt = '2026-11-30T10:00:00Z'
  const comments = [{ id: 1, author: 'alice', content: 'First', createdAt }, { id: 2, author: 'bob', content: 'Second', createdAt }]
  let rejectFirst!: (reason: Error) => void
  let resolveSecond!: () => void
  const onLike = vi.fn((id: number) => new Promise<void>((resolve, reject) => {
    if (id === 1) rejectFirst = reject
    else resolveSecond = resolve
  }))
  const heart = (id: number) => host.querySelector<HTMLButtonElement>(`[data-comment-id="${id}"] button[aria-pressed]`)!
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page"
      comments={comments} editor={{ drafts: {}, replyTo: null }} updateEditor={vi.fn()}
      submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} onLike={onLike} />))
    act(() => heart(1).click())
    expect(heart(1).getAttribute('aria-pressed')).toBe('true')
    expect(heart(2).disabled).toBe(false)
    expect(heart(2).getAttribute('aria-busy')).toBe('false')
    act(() => heart(2).click())
    expect(onLike.mock.calls.map(call => call[0])).toEqual([1, 2])
    await act(async () => rejectFirst(new Error('Failed')))
    expect(heart(1).getAttribute('aria-pressed')).toBe('false')
    expect(heart(2).getAttribute('aria-pressed')).toBe('true')
    await act(async () => resolveSecond())
  } finally { act(() => root.unmount()) }
})

it('automatically translates visible inline text and restores the original text', async () => {
  stubVisibleTranslation()
  const fetchMock = vi.fn().mockResolvedValue(translated('Hello from the thread'))
  vi.stubGlobal('fetch', fetchMock)
  const host = document.createElement('div')
  const root = createRoot(host)
  try {
    await act(async () => root.render(<FeedText inlineTranslation text="Xin chào từ bảng tin" api="" token="inline-test" target="en" maxLines={5} />))
    expect(fetchMock).toHaveBeenCalledTimes(1)
    expect(host.querySelector('p')?.textContent).toContain('Hello from the thread')
    expect(host.querySelector('button')?.textContent).toBe('Xem bản gốc')
    await act(async () => host.querySelector('button')!.click())
    expect(host.querySelector('p')?.textContent).toContain('Xin chào từ bảng tin')
  } finally { act(() => root.unmount()) }
})

it('uses the post owner and selected reply author in the comment placeholder', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  const comment = { id: 1, author: 'bob', authorDisplayName: 'Bob Le', content: 'Comment', createdAt: '2026-11-30T10:00:00Z' }
  const render = (replyTo: typeof comment | null) => act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" postAuthor="alice" postAuthorDisplayName="Alice Nguyen" comments={[comment]} editor={{ drafts: {}, replyTo }} updateEditor={vi.fn()} submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />))
  try {
    render(null)
    expect(container.querySelector('textarea')?.placeholder).toBe('Bình luận cho Alice Nguyen...')
    render(comment)
    expect(container.querySelector('textarea')?.placeholder).toBe('Trả lời Bob Le...')
    render(null)
    expect(container.querySelector('textarea')?.placeholder).toBe('Bình luận cho Alice Nguyen...')
  } finally { act(() => root.unmount()) }
})
function setupImageReplyComposer() {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class { observe() {} disconnect() {} })
  const host = document.createElement('div')
  document.body.appendChild(host)
  const root = createRoot(host)
  const upload = vi.fn(async (file: File) => [{
    storageRef: file.name, name: file.name, kind: 'image' as const,
    contentType: 'image/png', sizeBytes: file.size, url: 'https://example.invalid/' + file.name,
  }])
  const submit = vi.fn(async (_content: string, _parentId?: number, _attachments?: Array<{ storageRef: string }>) => [])
  const before = window.location.href
  function Fixture() {
    const [editor, setEditor] = useState<DiscussionDraft>({ replyTo: null, drafts: {} })
    return <FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page"
      comments={[]} editor={editor} updateEditor={setEditor} uploadCommentMedia={upload} postAuthor="alice" postAuthorDisplayName="Alice" postContent="Original post content"
      submit={submit} onEdit={async () => {}} onDelete={async () => {}}
      onReport={async () => {}} onAuthorOpen={() => {}} />
  }
  const render = (locale: string) => act(async () => root.render(
    <UiLocaleContext.Provider value={{ locale }}><Fixture /></UiLocaleContext.Provider>,
  ))
  const openButton = () => [...host.querySelectorAll<HTMLButtonElement>('[data-slot="comment-composer-tools"] > button')].at(-1)
  const fileInput = () => host.querySelector<HTMLInputElement>('[data-slot="reply-composer-file-input"]')
  const replyModal = () => document.querySelector<HTMLElement>('[data-slot="feed-reply-composer-modal"]')
  async function selectImages(files: File[]) {
    const picker = fileInput()!
    Object.defineProperty(picker, 'files', { configurable: true, value: files })
    await act(async () => picker.dispatchEvent(new Event('change', { bubbles: true })))
  }
  return { before, upload, submit, render, openButton, fileInput, replyModal, selectImages, async close() {
    await act(async () => root.unmount())
    host.remove()
  } }
}

async function withImageReplyComposer(run: (composer: ReturnType<typeof setupImageReplyComposer>) => Promise<void>) {
  const composer = setupImageReplyComposer()
  try { await run(composer) }
  finally { await composer.close() }
}

it('opens a URL-neutral image reply composer and keeps multiple uploaded images as a removable carousel', async () => {
  await withImageReplyComposer(async ({ before, upload, submit, render, openButton, fileInput, replyModal, selectImages }) => {
    await render('vi')
    const open = openButton()
    expect(open).not.toBeNull()
    const picker = fileInput()
    expect(picker?.multiple).toBe(true)
    const chooseFiles = vi.spyOn(picker!, 'click')
    await act(async () => open?.click())
    expect(chooseFiles).toHaveBeenCalledOnce()
    const modal = replyModal()
    expect(modal).not.toBeNull()
    expect(modal?.textContent).toContain('Original post content')
    expect(window.location.href).toBe(before)
    const one = new File(['first'], 'one.png', { type: 'image/png' })
    const two = new File(['second'], 'two.png', { type: 'image/png' })
    expect(document.activeElement).toBe(modal?.querySelector('header button'))
    await selectImages(Array.from({ length: 13 }, () => one))
    expect(upload).not.toHaveBeenCalled()
    await selectImages([one, two])
    expect(upload).toHaveBeenCalledTimes(2)
    expect(modal?.querySelectorAll('[data-slot="post-media-carousel"] [data-attachment-index]')).toHaveLength(2)
    const firstSlide = modal?.querySelector('[data-attachment-index="0"]')
    const remove = firstSlide?.querySelector<HTMLButtonElement>('button:last-child')
    expect(remove).not.toBeNull()
    await act(async () => remove?.click())
    expect(modal?.querySelectorAll('[data-slot="post-media-carousel"] [data-attachment-index]')).toHaveLength(1)
    expect(modal?.querySelector('img[alt="two.png"]')).not.toBeNull()
    const textarea = modal?.querySelector<HTMLTextAreaElement>('textarea')
    expect(textarea).not.toBeNull()
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(textarea, 'Ảnh kèm văn bản')
      textarea?.dispatchEvent(new Event('input', { bubbles: true }))
    })
    const send = modal?.querySelector<HTMLButtonElement>('footer button')
    expect(send?.textContent?.trim()).toBe('Gửi')
    await act(async () => send?.click())
    expect(submit).toHaveBeenCalledOnce()
    expect(submit.mock.calls[0]?.[0]).toBe('Ảnh kèm văn bản')
    expect(submit.mock.calls[0]?.[2]).toEqual([expect.objectContaining({ storageRef: 'two.png' })])
    expect(document.querySelector('[data-slot="feed-reply-composer-modal"]')).toBeNull()
    expect(window.location.href).toBe(before)
    await vi.waitFor(() => expect(document.activeElement).toBe(open))
  })
})

it.each(['en', 'zh', 'ja', 'ko', 'vi'])('localizes rejected image replies in %s without uploading them', async (locale) => {
  await withImageReplyComposer(async ({ upload, render, openButton, replyModal, selectImages }) => {
    await render('vi')
    await act(async () => openButton()?.click())
    const modal = replyModal()
    expect(modal).not.toBeNull()
    await render(locale)
    const image = new File(['first'], 'one.png', { type: 'image/png' })
    await selectImages(Array.from({ length: 13 }, () => image))
    expect(modal?.querySelector('[role="alert"]')?.textContent)
      .toBe(createUiTranslator(locale)('feed.commentMediaInvalid', { count: 12 }))
    expect(upload).not.toHaveBeenCalled()
  })
})

it('ignores a late image upload after discarding and reopening the reply composer', async () => {
  await withImageReplyComposer(async ({ upload, render, openButton, selectImages }) => {
    await render('vi')
    const open = openButton()
    const one = new File(['first'], 'one.png', { type: 'image/png' })
    let finishUpload: (() => void) | undefined
    upload.mockImplementationOnce(file => new Promise(resolve => {
      finishUpload = () => resolve([{
        storageRef: file.name, name: file.name, kind: 'image',
        contentType: 'image/png', sizeBytes: file.size, url: 'https://example.invalid/' + file.name,
      }])
    }))
    await act(async () => open?.click())
    await selectImages([one])
    const pendingModal = document.querySelector('[data-slot="feed-reply-composer-modal"]')
    await act(async () => pendingModal?.querySelector<HTMLButtonElement>('header button')?.click())
    const confirm = document.querySelector('[role="alertdialog"]')
    expect(confirm).not.toBeNull()
    await act(async () => confirm?.querySelectorAll('button')[1]?.click())
    expect(document.querySelector('[data-slot="feed-reply-composer-modal"]')).toBeNull()
    await act(async () => open?.click())
    await act(async () => finishUpload?.())
    expect(finishUpload).toBeTypeOf('function')
    expect(document.querySelector('img[alt="one.png"]')).toBeNull()
  })
})

it('previews a comment edit immediately and restores its draft when the server rejects it', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const comment = { id: 1, author: 'me', content: 'Original comment', createdAt: '2026-11-30T10:00:00Z' }
  let reject!: (error: Error) => void
  const onEdit = vi.fn(() => new Promise<void>((_, fail) => { reject = fail }))
  const noop = async () => {}
  const row = () => host.querySelector('[data-comment-id="1"]')!
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page"
      comments={[comment]} editor={{ drafts: {}, replyTo: null }} updateEditor={vi.fn()}
      submit={noop} onEdit={onEdit} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />))
    act(() => row().querySelector<HTMLButtonElement>('.feed-comment-menu button')!.click())
    act(() => [...document.body.querySelectorAll('button')].find(button => button.textContent === 'Chỉnh sửa bình luận')!.click())
    const input = row().querySelector('textarea')!
    act(() => {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(input, 'Edited comment')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    act(() => [...row().querySelectorAll('button')].find(button => button.textContent === 'Lưu')!.click())
    expect(onEdit).toHaveBeenCalledWith(1, 'Edited comment')
    expect(row().querySelector('.feed-text p')?.textContent).toBe('Edited comment')
    await act(async () => reject(new Error('Network failure')))
    expect(row().querySelector('textarea')?.value).toBe('Edited comment')
    act(() => [...row().querySelectorAll('button')].find(button => button.textContent === 'Hủy')!.click())
    expect(row().querySelector('.feed-text p')?.textContent).toBe('Original comment')
  } finally { act(() => root.unmount()); host.remove() }
})

it('hides a deleted comment immediately and restores it on failure', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('confirm', () => true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const comment = { id: 1, author: 'me', content: 'Delete me', createdAt: '2026-11-30T10:00:00Z' }
  let reject!: (error: Error) => void
  const onDelete = vi.fn(() => new Promise<void>((_, fail) => { reject = fail }))
  const noop = async () => {}
  const row = () => host.querySelector('[data-comment-id="1"]')
  try {
    act(() => root.render(<FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page"
      comments={[comment]} editor={{ drafts: {}, replyTo: null }} updateEditor={vi.fn()}
      submit={noop} onEdit={noop} onDelete={onDelete} onReport={noop} onAuthorOpen={vi.fn()} />))
    act(() => row()!.querySelector<HTMLButtonElement>('.feed-comment-menu button')!.click())
    act(() => [...document.body.querySelectorAll('button')].find(button => button.textContent === 'Xóa bình luận')!.click())
    expect(onDelete).toHaveBeenCalledWith(1)
    expect(row()).toBeNull()
    await act(async () => reject(new Error('Network failure')))
    expect(row()).not.toBeNull()
  } finally { act(() => root.unmount()); host.remove() }
})

it('does not regroup unchanged comment threads on draft renders and updates when data or sort changes', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('IntersectionObserver', class {
    observe() {}
    disconnect() {}
  })
  const group = vi.spyOn(commentThreads, 'groupCommentThreads')
  const order = vi.spyOn(commentThreads, 'orderCommentThreads')
  const container = document.createElement('div')
  const root = createRoot(container)
  const noop = async () => {}
  const comments: FeedComment[] = [
    { id: 1, author: 'alice', content: 'First comment', createdAt: '2026-01-01T00:00:00Z' },
    { id: 2, author: 'bob', content: 'Second comment', createdAt: '2026-01-02T00:00:00Z' },
    { id: 3, parentId: 1, author: 'alice', content: 'Reply', createdAt: '2026-01-03T00:00:00Z' },
  ]
  const render = (items: FeedComment[], draft: string, sortOrder: CommentSortOrder = 'oldest') => act(() => root.render(
    <FeedDiscussion api="" token="" target="" currentUser="me" variant="post-page" comments={items} sortOrder={sortOrder}
      editor={{ drafts: { 0: draft }, replyTo: null }} updateEditor={vi.fn()}
      submit={noop} onEdit={noop} onDelete={noop} onReport={noop} onAuthorOpen={vi.fn()} />
  ))
  try {
    render(comments, '')
    const initialGroup = group.mock.calls.length
    const initialOrder = order.mock.calls.length
    expect(initialGroup).toBeGreaterThan(0)
    expect(initialOrder).toBeGreaterThan(0)
    for (let i = 0; i < 20; i++) render(comments, String(i))
    expect(group).toHaveBeenCalledTimes(initialGroup)
    expect(order).toHaveBeenCalledTimes(initialOrder)

    render(comments, '', 'newest')
    expect(group).toHaveBeenCalledTimes(initialGroup)
    expect(order).toHaveBeenCalledTimes(initialOrder + 1)
    expect(container.querySelector('[data-slot="comment-thread"]')?.getAttribute('data-root-id')).toBe('2')

    const updated = comments.map(comment => comment.id === 1 ? { ...comment, content: 'Updated comment' } : comment)
    render(updated, '', 'newest')
    expect(group).toHaveBeenCalledTimes(initialGroup + 1)
    expect(order).toHaveBeenCalledTimes(initialOrder + 2)
    expect(container.textContent).toContain('Updated comment')
    expect(container.textContent).not.toContain('First comment')
  } finally {
    act(() => root.unmount())
    group.mockRestore()
    order.mockRestore()
  }
})
