// @vitest-environment jsdom
import { act, useRef, useState } from 'react'
import type { ReactNode } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { ApiContext } from '@/shared/context/ApiContext'
import PostComposer from './PostComposer'
import { UiLocaleContext } from '@/shared/i18n/locale'
import type { TaggedFriend } from './PostTagPicker'
import type { MediaAttachment } from '../../../shared/utils/media'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

function ComposerHarness({ cameraFirst = false, topics = false, busy = false, error = '', addFeedFiles = async () => undefined, mediaUploading = null }: { cameraFirst?: boolean; topics?: boolean; busy?: boolean; error?: string; addFeedFiles?: (files: File[]) => Promise<void>; mediaUploading?: 'chat' | 'feed' | 'story' | 'profile' | null }) {
  const [postTopic, setPostTopic] = useState<string[] | null>(topics ? ['Flutter'] : null)
  const [postText, setPostText] = useState(busy ? 'A draft' : '')
  const [postBackground, setPostBackground] = useState('')
  const [postAttachments, setPostAttachments] = useState<MediaAttachment[]>([])
  const [showPostBackgrounds, setShowPostBackgrounds] = useState(false)
  const [postVisibility, setPostVisibility] = useState<'public' | 'friends' | 'private'>('public')
  const [taggedFriends, setTaggedFriends] = useState<TaggedFriend[]>([])
  const [feelingId, setFeelingId] = useState('')
  const postComposerRef = useRef<HTMLTextAreaElement>(null)
  const feedAlbumInputRef = useRef<HTMLInputElement>(null)

  return <PostComposer submitError={error} popup={topics || busy || !!error} postTopic={postTopic} setPostTopic={topics ? setPostTopic : undefined} cameraFirst={cameraFirst} name="viewer" createPost={vi.fn()} postComposerRef={postComposerRef}
    postBackground={postBackground} setPostBackground={setPostBackground} pendingPost={busy ? {id: -1, author: 'viewer', content: postText, createdAt: '', likes: 0, liked: false, comments: []} : null}
    postText={postText} setPostText={setPostText} taggableFriends={[]}
    taggedFriends={taggedFriends} setTaggedFriends={setTaggedFriends} feelingId={feelingId}
    setFeelingId={setFeelingId} feedAlbumInputRef={feedAlbumInputRef}
    addFeedFiles={addFeedFiles} postAttachments={postAttachments}
    setPostAttachments={setPostAttachments} mediaUploading={mediaUploading}
    showPostBackgrounds={showPostBackgrounds} setShowPostBackgrounds={setShowPostBackgrounds}
    postVisibility={postVisibility} setPostVisibility={setPostVisibility} />
}

let host: HTMLDivElement | undefined
let root: Root | undefined

function mount(ui: ReactNode) {
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
  act(() => root?.render(ui))
}

afterEach(() => {
  if (root) act(() => root?.unmount())
  root = undefined
  host?.remove()
  host = undefined
})

it('keeps desktop Newsfeed in the text composer without opening camera', () => {
  vi.stubGlobal('matchMedia', vi.fn(() => ({ matches: false, addEventListener: vi.fn(), removeEventListener: vi.fn() })))
  try {
    mount(<ComposerHarness cameraFirst />)
    expect(host?.querySelector('textarea')).not.toBeNull()
    expect(host?.querySelector('[data-slot="newsfeed-camera"]')).toBeNull()
  } finally {
    vi.unstubAllGlobals()
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  }
})

it('opens the camera first on touch-first mobile Newsfeed', () => {
  vi.stubGlobal('matchMedia', vi.fn(() => ({ matches: true, addEventListener: vi.fn(), removeEventListener: vi.fn() })))
  try {
    mount(<ComposerHarness cameraFirst />)
    expect(host?.querySelector('[data-slot="newsfeed-camera"]')).not.toBeNull()
    expect(host?.querySelector('textarea')).toBeNull()
  } finally {
    vi.unstubAllGlobals()
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  }
})

it('does not show public location disclosure in composer', () => {
  mount(<ComposerHarness />)

  expect(Array.from(host?.querySelectorAll('p') ?? []).some(paragraph => paragraph.textContent?.includes('BigDataCloud'))).toBe(false)
})

it('localizes audience labels and descriptions in all five locales, retaining selection', () => {
  const render = (locale: string) => root!.render(<UiLocaleContext.Provider value={{ locale }}><ComposerHarness /></UiLocaleContext.Provider>)
  mount(<UiLocaleContext.Provider value={{locale:'vi'}}><ComposerHarness /></UiLocaleContext.Provider>)
  const trigger = () => host!.querySelector<HTMLButtonElement>('.smart-audience-trigger')!
  act(() => trigger().dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })))
  for (const [locale, heading, publicLabel, friendsLabel, privateLabel] of [
    ['vi','Ai có thể xem bài viết?','Công khai','Bạn bè','Chỉ mình tôi'],
    ['en','Who can see your post?','Public','Friends','Only me'],
    ['zh','谁可以查看你的帖子？','公开','好友','仅自己'],
    ['ja','投稿を閲覧できる人は？','公開','友達','自分のみ'],
    ['ko','누가 게시물을 볼 수 있나요?','공개','친구','나만 보기'],
  ]) {
    act(() => render(locale))
    expect(host!.querySelector('.smart-audience-menu-heading strong')?.textContent).toBe(heading)
    expect([...host!.querySelectorAll('[role="menuitemradio"]')].map(el => el.getAttribute('aria-label'))).toEqual([publicLabel,friendsLabel,privateLabel])
    expect(host!.querySelector('[aria-checked="true"]')?.getAttribute('aria-label')).toBe(publicLabel)
  }
  act(() => (host!.querySelectorAll<HTMLElement>('[role="menuitemradio"]')[2]).click())
  act(() => render('en'))
  expect(trigger().textContent).toBe('Only me')
  act(() => trigger().dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })))
  expect(host!.querySelector('[aria-checked="true"]')?.getAttribute('aria-label')).toBe('Only me')
})
it('restores selected topics when switching destinations and requires a topic for topic posts', () => {
  mount(<ApiContext.Provider value={{ apiFetch: vi.fn(), pendingRequests: { current: new Set() }, mutationRequests: { current: new Map() } }}>
    <ComposerHarness topics />
  </ApiContext.Provider>)
  const destination = host!.querySelector<HTMLButtonElement>('.post-composer-destination')!
  const switchTo = (value: string) => {
    act(() => destination.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })))
    const options = Array.from(document.querySelectorAll<HTMLElement>('[data-slot="dropdown-menu-radio-item"]'))
    expect(options).toHaveLength(2)
    act(() => options[value === 'personal' ? 0 : 1].click())
  }
  const textarea = host!.querySelector('textarea')!
  act(() => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(textarea, 'Hello')
    textarea.dispatchEvent(new Event('input', { bubbles: true }))
  })
  const submit = host!.querySelector<HTMLButtonElement>('.post-composer-submit')!
  switchTo('personal')
  const audienceTrigger = host!.querySelector<HTMLButtonElement>('.smart-audience-trigger')!
  expect(destination.getAttribute('data-slot')).toBe('button')
  expect(audienceTrigger.getAttribute('data-slot')).toBe('button')
  expect(destination.className.replace('post-composer-destination', '')).toBe(audienceTrigger.className.replace('smart-audience-trigger', ''))
  expect(host!.textContent).not.toContain('# Flutter')
  expect(submit.disabled).toBe(false)
  switchTo('topic')
  expect(host!.textContent).toContain('# Flutter')
  const remove = Array.from(host!.querySelectorAll('button')).find(button => button.getAttribute('aria-label')?.includes('Flutter'))!
  act(() => remove.click())
  expect(submit.disabled).toBe(true)
  expect(host!.querySelector('[role="status"]')).not.toBeNull()
  expect(textarea.value).toBe('Hello')
})

it('shows pending feedback, announces a long wait, and clears it when submission settles', () => {
  vi.useFakeTimers()
  try {
    mount(<UiLocaleContext.Provider value={{ locale: 'en' }}><ComposerHarness busy /></UiLocaleContext.Provider>)
    const button = host!.querySelector<HTMLButtonElement>('.post-composer-submit')!
    expect(button.disabled).toBe(true)
    expect(button.getAttribute('aria-busy')).toBe('true')
    expect(button.querySelector('svg')).not.toBeNull()
    expect(host!.querySelector<HTMLInputElement>('input[type="file"]')?.disabled).toBe(true)
    expect(host!.querySelector<HTMLButtonElement>('.post-composer-more')?.disabled).toBe(true)
    act(() => { vi.advanceTimersByTime(8000) })
    expect(host!.textContent).toContain('Waiting for confirmation')
    act(() => root!.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><ComposerHarness error="Connection lost" /></UiLocaleContext.Provider>))
    expect(host!.textContent).not.toContain('Waiting for confirmation')
    expect(host!.querySelector('[role="alert"]')?.textContent).toBe('Connection lost')
    expect(host!.querySelector('textarea')?.value).toBe('A draft')
    expect(button.disabled).toBe(false)
  } finally {
    vi.useRealTimers()
  }
})

it('keeps the popup editor at a fixed scrollable height for long drafts', () => {
  mount(<ComposerHarness error="Draft" />)
  const textarea = host!.querySelector('textarea')!
  const longDraft = 'A long caption.\n'.repeat(120)
  act(() => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(textarea, longDraft)
    textarea.dispatchEvent(new Event('input', { bubbles: true }))
  })
  expect(textarea.value).toBe(longDraft)
  expect(textarea.classList.contains('h-38')).toBe(true)
  expect(textarea.classList.contains('overflow-y-auto')).toBe(true)
  expect(textarea.style.height).toBe('')
  expect(host!.querySelector('.post-composer-submit')).not.toBeNull()
  act(() => {
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value')!.set!.call(textarea, 'Short')
    textarea.dispatchEvent(new Event('input', { bubbles: true }))
  })
  expect(textarea.value).toBe('Short')
  expect(textarea.style.height).toBe('')
})

it('opens the camera from the desktop toolbar and returns to the existing draft', () => {
  mount(<UiLocaleContext.Provider value={{ locale: 'en' }}><ComposerHarness /></UiLocaleContext.Provider>)
  const camera = host!.querySelector<HTMLButtonElement>('button[aria-label="Take photo"]')!
  expect(camera).not.toBeNull()
  act(() => camera.click())
  expect(host!.querySelector('[data-slot="newsfeed-camera"]')).not.toBeNull()
  const back = Array.from(host!.querySelectorAll('button')).find(button => button.textContent?.trim() && button.textContent.trim() !== 'Retry')!
  act(() => back.click())
  expect(host!.querySelector('textarea')).not.toBeNull()
  expect(host!.querySelector('[data-slot="newsfeed-camera"]')).toBeNull()
})

it('uses equal-sized background swatches and retains the selected background', () => {
  mount(<ComposerHarness />)
  const background = host!.querySelector<HTMLButtonElement>('[aria-expanded="false"].post-composer-tool[aria-pressed]')!
  act(() => background.click())
  const swatches = Array.from(host!.querySelectorAll<HTMLButtonElement>('.feed-palette-dot'))
  expect(swatches).toHaveLength(6)
  expect(swatches.every(button => button.classList.contains('size-9') && button.classList.contains('shrink-0'))).toBe(true)
  expect(swatches[0].getAttribute('aria-pressed')).toBe('true')
  act(() => swatches[1].click())
  expect(swatches[0].getAttribute('aria-pressed')).toBe('false')
  expect(swatches[1].getAttribute('aria-pressed')).toBe('true')
  expect(swatches[1].querySelector('svg')).not.toBeNull()
  expect(host!.querySelector('textarea')?.classList.contains('placeholder:text-white')).toBe(true)
  act(() => swatches[3].click())
  expect(host!.querySelector('textarea')?.classList.contains('placeholder:text-black')).toBe(true)
  act(() => swatches[0].click())
  expect(host!.querySelector('textarea')?.classList.contains('placeholder:text-muted-foreground')).toBe(true)
})

function pasteIntoComposer(clipboardData: { items?: Array<{kind: string; getAsFile: () => File | null}>; files?: File[]; types?: string[] }) {
  const event = new Event('paste', { bubbles: true, cancelable: true })
  Object.defineProperty(event, 'clipboardData', { value: clipboardData })
  act(() => host!.querySelector('textarea')!.dispatchEvent(event))
  return event
}

it('uploads pasted clipboard images once, with filenames for screenshots', () => {
  const addFeedFiles = vi.fn(async (_files: File[]) => undefined)
  mount(<ComposerHarness addFeedFiles={addFeedFiles} />)
  const screenshot = new File(['screenshot'], '', { type: 'image/png' })
  const photo = new File(['photo'], 'travel.jpg', { type: 'image/jpeg' })
  const document = new File(['document'], 'notes.pdf', { type: 'application/pdf' })
  const files = [screenshot, photo, document]
  const event = pasteIntoComposer({ items: files.map(file => ({ kind: 'file', getAsFile: () => file })), files })
  expect(event.defaultPrevented).toBe(true)
  expect(addFeedFiles).toHaveBeenCalledTimes(1)
  const uploaded = addFeedFiles.mock.calls[0][0]
  expect(uploaded).toHaveLength(2)
  expect(uploaded[0].name).toMatch(/^clipboard-.*\.png$/)
  expect(uploaded[0].size).toBe(screenshot.size)
  expect(uploaded[0].type).toBe('image/png')
  expect(uploaded[1]).toBe(photo)
})

it('supports clipboard files fallback without interrupting text or non-image paste', () => {
  const addFeedFiles = vi.fn(async (_files: File[]) => undefined)
  mount(<ComposerHarness addFeedFiles={addFeedFiles} />)
  expect(pasteIntoComposer({ items: [{kind: 'string', getAsFile: () => null}], files: [], types: ['text/plain'] }).defaultPrevented).toBe(false)
  expect(pasteIntoComposer({ files: [new File(['pdf'], 'test.pdf', { type: 'application/pdf' })] }).defaultPrevented).toBe(false)
  expect(addFeedFiles).not.toHaveBeenCalled()
  const photo = new File(['photo'], 'travel.webp', { type: 'image/webp' })
  expect(pasteIntoComposer({ items: [], files: [photo] }).defaultPrevented).toBe(true)
  expect(addFeedFiles).toHaveBeenCalledExactlyOnceWith([photo])
})

it('does not start another upload while submitting or uploading media', () => {
  const addFeedFiles = vi.fn(async (_files: File[]) => undefined)
  mount(<ComposerHarness busy addFeedFiles={addFeedFiles} />)
  const files = [new File(['photo'], 'travel.png', { type: 'image/png' })]
  pasteIntoComposer({ files })
  act(() => root!.render(<ComposerHarness mediaUploading="chat" addFeedFiles={addFeedFiles} />))
  pasteIntoComposer({ files })
  act(() => root!.render(<ComposerHarness mediaUploading="feed" addFeedFiles={addFeedFiles} />))
  pasteIntoComposer({ files })
  expect(addFeedFiles).not.toHaveBeenCalled()
})
