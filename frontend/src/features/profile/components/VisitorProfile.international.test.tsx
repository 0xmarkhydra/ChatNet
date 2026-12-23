// @vitest-environment jsdom
import { act, type ComponentProps } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, createMemoryRouter, RouterProvider } from 'react-router-dom'
import { SessionContext } from '../../../shared/context/SessionContext'
import type { Session } from '../../../shared/types/session'
import { describe, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import VisitorProfile from './VisitorProfile'
import type { Post } from '../../feed'
import { loadVisitorProfile, loadVisitorPosts, reactToVisitorPost } from '../api/profile'

vi.mock('../api/profile', () => ({
  loadVisitorProfile: vi.fn(), loadVisitorPosts: vi.fn(), reactToVisitorPost: vi.fn(),
}))
vi.mock('./VisitorProfileHero', () => ({
  default: ({ profile, action }: { profile: { displayName: string }; action: string }) => <div>{profile.displayName}<button>{action}</button></div>,
}))
const cardHandlers = vi.hoisted(() => new Map<number, { sync: (post: import('../../feed').Post) => void; remove: (id: number) => void; notice: (message: string) => void }>())
vi.mock('../../feed/components/FeedPostCard', () => ({
  default: ({ post, like, likePreviews, syncFeedPost, removeFeedPost, setNotice }: { post: Post; like: (post: Post, emoji: string) => Promise<void>; likePreviews: Record<number, boolean>; syncFeedPost: (post: Post) => void; removeFeedPost: (id: number) => void; setNotice: (message: string) => void }) => {
    cardHandlers.set(post.id, { sync: syncFeedPost, remove: removeFeedPost, notice: setNotice })
    return <button data-reaction={post.id} aria-pressed={Boolean(post.liked)} disabled={likePreviews[post.id] !== undefined}
      onClick={() => void like(post, post.myReaction || '❤️')}>{post.likes ?? 0}</button>
  },
}))

const props: ComponentProps<typeof VisitorProfile> = {
  username: 'aki', request: async () => new Response('[]'), currentUser: 'me', token: 'session',
  targetLanguage: 'en', relationship: () => 'incoming', friendBusy: null,
  onFriend: async () => {}, onRemoveFriend: async () => {}, onMessage: async () => {},
  onPostOpen: () => {}, onReactionUsers: () => {}, onUpdated: () => {}, updates: [],
  onDeleted: () => {}, feedback: () => {},
}
const profile = { id: 1, username: 'aki', displayName: '佐藤 明', city: '京都市', bio: '旅が好きです', avatarSet: false, coverSet: false, allowFriendRequests: true }
const json = (data: unknown) => new Response(JSON.stringify(data))
const locales = ['vi', 'en', 'zh', 'ja', 'ko']

async function withProfile(test: (render: (locale: string, overrides?: Partial<ComponentProps<typeof VisitorProfile>>) => Promise<void>, host: HTMLDivElement) => Promise<void>) {
  const environment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
  const previous = environment.IS_REACT_ACT_ENVIRONMENT
  environment.IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const render = async (locale: string, overrides?: Partial<ComponentProps<typeof VisitorProfile>>) => {
    await act(async () => root.render(<MemoryRouter><UiLocaleContext.Provider value={{ locale }}><VisitorProfile {...props} {...overrides} /></UiLocaleContext.Provider></MemoryRouter>))
    if (host.querySelector('#visitor-profile-tab-travel[aria-selected="true"]')) {
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-posts')?.click())
    }
  }
  try { await test(render, host) }
  finally {
    await act(async () => root.unmount())
    host.remove()
    environment.IS_REACT_ACT_ENVIRONMENT = previous
    cardHandlers.clear()
    vi.resetAllMocks()
  }
}

describe('International visitor profile', () => {
  it('switches all five locales without fetching again or translating user data', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([]))
    await withProfile(async (render, host) => {
      for (const locale of locales) {
        await render(locale)
        const t = createUiTranslator(locale)
        expect(host.textContent).toContain(t('profile.acceptFriendRequest'))
        expect(host.textContent).toContain(t('profile.noVisitorPosts'))
        expect(host.textContent).toContain('佐藤 明')
        expect(host.textContent).toContain('京都市')
      }
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-about')?.click())
      await render('en')
      expect(host.querySelector('#visitor-profile-tab-about')?.getAttribute('aria-selected')).toBe('true')
      expect(host.textContent).toContain('旅が好きです')
      expect(host.textContent).toContain(createUiTranslator('en')('profile.publicInfoOnly'))
      expect(loadVisitorProfile).toHaveBeenCalledTimes(1)
      expect(loadVisitorPosts).toHaveBeenCalledTimes(1)
    })
  })

  it('localizes unavailable errors on language change without a new network request', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => new Response('', { status: 404 }))
    await withProfile(async (render, host) => {
      for (const locale of locales) {
        await render(locale)
        expect(host.querySelector('[role="alert"]')?.textContent).toContain(createUiTranslator(locale)('profile.visitorUnavailable'))
      }
      expect(loadVisitorProfile).toHaveBeenCalledTimes(1)
    })
  })

  it('loads older media from the active gallery even when first page has no images', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(Array.from({ length: 15 }, (_, i) => ({ id: 30-i, attachments: [] }))))
      .mockResolvedValueOnce(json([{ id: 15, attachments: [{ kind: 'image', storageRef: 'old-photo', url: '/old.jpg', name: '京都.jpg' }] }]))
    await withProfile(async (render, host) => {
      await render('en')
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-image')?.click())
      const load = host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')
      expect(load).not.toBeNull()
      await act(async () => load?.click())
      expect(host.querySelector('.visitor-media-grid img')?.getAttribute('alt')).toBe('京都.jpg')
      expect(host.querySelector('#visitor-profile-tab-content .profile-page-more-posts')).toBeNull()
    })
  })
  it('removes revoked friends-only media, ignores a pending page and permits pagination after reconciliation', async () => {
    const image = (id: number, url: string, visibility: 'public' | 'friends') => ({
      id, visibility, attachments: [{ kind: 'image', storageRef: String(id), url, name: url }],
    })
    const first = Array.from({ length: 15 }, (_, i) => image(30-i, '/friends-' + i + '.jpg', 'friends'))
    const publicPage = Array.from({ length: 15 }, (_, i) => image(100-i, '/public-' + i + '.jpg', 'public'))
    let resolveOldPage: (response: Response) => void = () => {}
    let resolvePublic: (response: Response) => void = () => {}
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(first))
      .mockImplementationOnce(() => new Promise(resolve => { resolveOldPage = resolve }))
      .mockImplementationOnce(() => new Promise(resolve => { resolvePublic = resolve }))
      .mockResolvedValueOnce(json([image(85, '/public-older.jpg', 'public')]))
    await withProfile(async (render, host) => {
      await render('en', { relationship: () => 'accepted' })
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-image')?.click())
      expect(host.querySelector('img[src="/friends-0.jpg"]')).not.toBeNull()
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      await render('en', { relationship: () => 'none' })
      expect(host.querySelector('img[src="/friends-0.jpg"]')).toBeNull()
      expect(host.querySelector('#visitor-profile-tab-content [role="status"]')).not.toBeNull()
      await act(async () => resolveOldPage(json([image(15, '/stale-friends.jpg', 'friends')])))
      expect(host.querySelector('img[src="/stale-friends.jpg"]')).toBeNull()
      await act(async () => resolvePublic(json(publicPage)))
      expect(host.querySelector('img[src="/public-0.jpg"]')).not.toBeNull()
      expect(host.querySelector('img[src="/friends-0.jpg"]')).toBeNull()
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(host.querySelector('img[src="/public-older.jpg"]')).not.toBeNull()
      expect(loadVisitorPosts).toHaveBeenCalledTimes(4)
    })
  })

  it('keeps the server cursor after feed visibility updates and reconciles an in-flight media page', async () => {
    const image = (id: number, visibility: Post['visibility'] = 'public'): Post => ({
      id, author: 'aki', visibility, content: '', likes: 0, liked: false, comments: [], createdAt: '2026-01-01',
      attachments: [{ kind: 'image', storageRef: String(id), url: '/photo-' + id + '.jpg', name: 'photo-' + id, sizeBytes: 20, contentType: 'image/jpeg' }],
    })
    const first = Array.from({ length: 15 }, (_, i) => image(30-i))
    const privateUpdates = first.map(post => ({ ...post, visibility: 'private' as const }))
    let resolvePage: (response: Response) => void = () => {}
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(first))
      .mockImplementationOnce(() => new Promise(resolve => { resolvePage = resolve }))
    await withProfile(async (render, host) => {
      await render('en')
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-image')?.click())
      expect(host.querySelectorAll('.visitor-media-grid img')).toHaveLength(15)
      await render('en', { updates: privateUpdates })
      expect(host.querySelectorAll('.visitor-media-grid img')).toHaveLength(0)
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(loadVisitorPosts).toHaveBeenLastCalledWith(expect.any(Function), 'aki', 16)
      await render('en', { updates: [...privateUpdates, image(15, 'private')] })
      await act(async () => resolvePage(json([image(15), image(14), image(14)])))
      expect(host.querySelector('img[src="/photo-15.jpg"]')).toBeNull()
      expect(host.querySelectorAll('.visitor-media-grid img[src="/photo-14.jpg"]')).toHaveLength(1)
      expect(host.querySelectorAll('.profile-page-recent-grid img[src="/photo-14.jpg"]')).toHaveLength(1)
    })
  })

  const reactionPost: Post = { id: 7, author: 'aki', content: 'Kyoto', likes: 4, liked: false, comments: [], commentCount: 3, saved: true, visibility: 'public', createdAt: '2026-01-01' }

  it('previews a reaction immediately and merges confirmed fields without dropping saved or comments', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    let resolve: (response: Response) => void = () => {}
    vi.mocked(reactToVisitorPost).mockImplementation(() => new Promise(done => { resolve = done }))
    const onUpdated = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated })
      const button = () => host.querySelector<HTMLButtonElement>('[data-reaction="7"]')!
      expect(button().textContent).toBe('4')
      await act(async () => { button().click(); button().click() })
      expect(button().getAttribute('aria-pressed')).toBe('true')
      expect(button().textContent).toBe('5')
      expect(button().disabled).toBe(true)
      expect(reactToVisitorPost).toHaveBeenCalledTimes(1)
      expect(onUpdated).not.toHaveBeenCalled()
      await act(async () => resolve(json({ id: 7, liked: true, likes: 6, myReaction: '❤️' })))
      expect(button().textContent).toBe('6')
      expect(button().disabled).toBe(false)
      expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({ id: 7, saved: true, commentCount: 3, likes: 6, liked: true }))
    })
  })

  it('verifies lost ACK by GET without replaying the toggle', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    vi.mocked(reactToVisitorPost).mockRejectedValue(new Error('lost ACK'))
    const request = vi.fn(async (path: string) => path === '/api/posts/7?comments=none' ? json({ id: 7, liked: true, likes: 5, myReaction: '❤️' }) : json([]))
    const onUpdated = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { request, onUpdated })
      await act(async () => host.querySelector<HTMLButtonElement>('[data-reaction="7"]')?.click())
      expect(reactToVisitorPost).toHaveBeenCalledTimes(1)
      expect(request).toHaveBeenCalledWith('/api/posts/7?comments=none', { cache: 'no-store' })
      expect(onUpdated).toHaveBeenCalledWith(expect.objectContaining({ id: 7, saved: true, commentCount: 3, liked: true }))
      expect(host.querySelector('[data-reaction="7"]')?.getAttribute('aria-pressed')).toBe('true')
    })
  })

  it('rolls back an unverified preview and the next click verifies rather than repeating the POST', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    vi.mocked(reactToVisitorPost).mockRejectedValue(new Error('lost ACK'))
    const request = vi.fn(async (path: string) => path === '/api/posts/7?comments=none' ? new Response('', { status: 503 }) : json([]))
    const feedback = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { request, feedback })
      const button = () => host.querySelector<HTMLButtonElement>('[data-reaction="7"]')!
      await act(async () => button().click())
      expect(button().getAttribute('aria-pressed')).toBe('false')
      expect(button().textContent).toBe('4')
      expect(feedback).toHaveBeenCalledWith(createUiTranslator('en')('feed.reactionVerifyFailed'), 'error')
      request.mockImplementation(async path => path === '/api/posts/7?comments=none' ? json({ id: 7, liked: true, likes: 5, myReaction: '❤️' }) : json([]))
      await act(async () => button().click())
      expect(reactToVisitorPost).toHaveBeenCalledTimes(1)
      expect(button().getAttribute('aria-pressed')).toBe('true')
    })
  })

  it('ignores a reaction ACK from a former session', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    let resolve: (response: Response) => void = () => {}
    vi.mocked(reactToVisitorPost).mockImplementation(() => new Promise(done => { resolve = done }))
    const onUpdated = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated })
      await act(async () => host.querySelector<HTMLButtonElement>('[data-reaction="7"]')?.click())
      await render('en', { token: 'new-session', onUpdated })
      expect(host.querySelector('[data-reaction="7"]')?.getAttribute('aria-pressed')).toBe('false')
      await act(async () => resolve(json({ id: 7, liked: true, likes: 5, myReaction: '❤️' })))
      expect(onUpdated).not.toHaveBeenCalled()
      expect(host.querySelector('[data-reaction="7"]')?.getAttribute('aria-pressed')).toBe('false')
    })
  })

  it('ignores save, delete and notice callbacks belonging to an earlier session', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    const onUpdated = vi.fn(), onDeleted = vi.fn(), feedback = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated, onDeleted, feedback })
      const old = cardHandlers.get(7)!
      await render('en', { token: 'another-session', onUpdated, onDeleted, feedback })
      await act(async () => {
        old.sync({ ...reactionPost, saved: false })
        old.remove(7)
        old.notice('stale')
      })
      expect(onUpdated).not.toHaveBeenCalled()
      expect(onDeleted).not.toHaveBeenCalled()
      expect(feedback).not.toHaveBeenCalled()
      expect(host.querySelector('[data-reaction="7"]')).not.toBeNull()
    })
  })

  it('does not resurrect a confirmed deletion from a late update or overlapping page', async () => {
    const first = Array.from({ length: 15 }, (_, i) => ({ ...reactionPost, id: 30 - i }))
    let resolvePage: (response: Response) => void = () => {}
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(first))
      .mockImplementationOnce(() => new Promise(done => { resolvePage = done }))
    const onUpdated = vi.fn(), onDeleted = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated, onDeleted })
      const old = cardHandlers.get(16)!
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      await act(async () => old.remove(16))
      expect(onDeleted).toHaveBeenCalledWith(16)
      expect(host.querySelector('[data-reaction="16"]')).toBeNull()
      await act(async () => old.sync({ ...reactionPost, id: 16, saved: false }))
      expect(onUpdated).not.toHaveBeenCalled()
      await act(async () => resolvePage(json([{ ...reactionPost, id: 16 }, { ...reactionPost, id: 15 }])))
      expect(host.querySelector('[data-reaction="16"]')).toBeNull()
      expect(host.querySelector('[data-reaction="15"]')).not.toBeNull()
    })
  })

  it('does not forward a reaction ACK after a confirmed delete', async () => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockImplementation(async () => json([reactionPost]))
    let resolve: (response: Response) => void = () => {}
    vi.mocked(reactToVisitorPost).mockImplementation(() => new Promise(done => { resolve = done }))
    const onUpdated = vi.fn(), onDeleted = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated, onDeleted })
      const old = cardHandlers.get(7)!
      await act(async () => host.querySelector<HTMLButtonElement>('[data-reaction="7"]')?.click())
      await act(async () => old.remove(7))
      await act(async () => resolve(json({ id: 7, liked: true, likes: 5, myReaction: '❤️' })))
      expect(onUpdated).not.toHaveBeenCalled()
      expect(onDeleted).toHaveBeenCalledTimes(1)
      expect(host.querySelector('[data-reaction="7"]')).toBeNull()
    })
  })

  it.each([false, true])('restores at most three fresh pages on Back, failing closed on denied access (%s)', async denied => {
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    const media = { ...reactionPost, attachments: [{ kind: 'image', storageRef: 'kyoto', url: '/kyoto.jpg', name: 'Kyoto', sizeBytes: 20, contentType: 'image/jpeg' }] }
    let resolveReturn: (response: Response) => void = () => {}
    const page = (top: number) => Array.from({ length: 15 }, (_, i) => ({ ...media, id: top - i }))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(page(60)))
      .mockResolvedValueOnce(json(page(45)))
      .mockResolvedValueOnce(json(page(30)))
      .mockResolvedValueOnce(json(page(15)))
      .mockImplementationOnce(() => new Promise(done => { resolveReturn = done }))
      .mockImplementationOnce(async () => denied ? new Response('', { status: 403 }) : json(page(45)))
      .mockResolvedValueOnce(json(page(30)))
    const session: Session = { sessionId: 'history-session', token: 'session', user: { id: 123, username: 'me', displayName: 'Me', email: '' } }
    const sessionRef = { current: session }
    const router = createMemoryRouter([
      { path: '/:username/*', element: <VisitorProfile {...props} /> },
      { path: '/other', element: <div>Other page</div> },
    ], { initialEntries: ['/aki'] })
    const env = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previous = env.IS_REACT_ACT_ENVIRONMENT
    env.IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const height = vi.spyOn(HTMLElement.prototype, 'scrollHeight', 'get').mockReturnValue(1200)
    const viewport = vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(400)
    const scrollToDescriptor = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
    Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: function (this: HTMLElement, options: ScrollToOptions) { this.scrollTop = options.top ?? 0 } })
    try {
      await act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef }}><RouterProvider router={router} /></SessionContext.Provider>))
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-image')?.click())
      for (let i = 0; i < 3; i++) await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(host.querySelectorAll('.visitor-media-grid img')).toHaveLength(60)
      const scroller = host.querySelector<HTMLDivElement>('.visitor-scroll')!
      await act(async () => { scroller.scrollTop = 240; scroller.dispatchEvent(new Event('scroll')) })
      await act(async () => router.navigate('/other'))
      await act(async () => router.navigate(-1))
      expect(loadVisitorProfile).toHaveBeenLastCalledWith(expect.any(Function), 'aki', true)
      expect(loadVisitorPosts).toHaveBeenLastCalledWith(expect.any(Function), 'aki', undefined, true)
      expect(host.querySelector('img[src="/kyoto.jpg"]')).toBeNull()
      await act(async () => resolveReturn(json(page(60))))
      expect(loadVisitorPosts).toHaveBeenNthCalledWith(6, expect.any(Function), 'aki', 46, true)
      if (denied) {
        expect(loadVisitorPosts).toHaveBeenCalledTimes(6)
        expect(host.querySelector('img[src="/kyoto.jpg"]')).toBeNull()
        expect(host.querySelector('[role="alert"]')).not.toBeNull()
        expect(host.querySelector<HTMLDivElement>('.visitor-scroll')?.scrollTop).toBe(0)
      } else {
        expect(loadVisitorPosts).toHaveBeenNthCalledWith(7, expect.any(Function), 'aki', 31, true)
        expect(loadVisitorPosts).toHaveBeenCalledTimes(7)
        expect(host.querySelector('#visitor-profile-tab-image')?.getAttribute('aria-selected')).toBe('true')
        expect(host.querySelectorAll('.visitor-media-grid img')).toHaveLength(45)
        expect(host.querySelector<HTMLDivElement>('.visitor-scroll')?.scrollTop).toBe(240)
      }
    } finally {
      await act(async () => root.unmount())
      router.dispose()
      host.remove()
      height.mockRestore()
      viewport.mockRestore()
      if (scrollToDescriptor) Object.defineProperty(HTMLElement.prototype, 'scrollTo', scrollToDescriptor)
      else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
      env.IS_REACT_ACT_ENVIRONMENT = previous
      cardHandlers.clear()
      vi.resetAllMocks()
    }
  })

  it('invalidates the visible timeline when the server denies an older page', async () => {
    const first = Array.from({ length: 15 }, (_, i) => ({ ...reactionPost, id: 30 - i }))
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(first))
      .mockResolvedValueOnce(new Response('', { status: 403 }))
      .mockResolvedValueOnce(json([{ ...reactionPost, id: 99 }]))
    await withProfile(async (render, host) => {
      await render('en')
      expect(host.querySelectorAll('[data-reaction]')).toHaveLength(15)
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(host.querySelectorAll('[data-reaction]')).toHaveLength(0)
      expect(host.querySelector('[role="alert"]')).not.toBeNull()
      expect(host.querySelector('#visitor-profile-tab-content .profile-page-more-posts')).toBeNull()
      await act(async () => host.querySelector<HTMLButtonElement>('[role="alert"] button')?.click())
      expect(loadVisitorPosts).toHaveBeenLastCalledWith(expect.any(Function), 'aki', undefined, true)
      expect(host.querySelector('[data-reaction="99"]')).not.toBeNull()
    })
  })

  it('ignores outstanding post mutations after the timeline loses authorization', async () => {
    const first = Array.from({ length: 15 }, (_, i) => ({ ...reactionPost, id: 30 - i }))
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts)
      .mockResolvedValueOnce(json(first))
      .mockResolvedValueOnce(new Response('', { status: 403 }))
    let resolve: (response: Response) => void = () => {}
    vi.mocked(reactToVisitorPost).mockImplementation(() => new Promise(done => { resolve = done }))
    const onUpdated = vi.fn(), onDeleted = vi.fn(), feedback = vi.fn()
    await withProfile(async (render, host) => {
      await render('en', { onUpdated, onDeleted, feedback })
      const old = cardHandlers.get(30)!
      await act(async () => host.querySelector<HTMLButtonElement>('[data-reaction="30"]')?.click())
      expect(reactToVisitorPost).toHaveBeenCalledTimes(1)
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(host.querySelectorAll('[data-reaction]')).toHaveLength(0)
      await act(async () => {
        old.sync({ ...first[0], saved: false })
        old.remove(30)
        old.notice('stale')
        resolve(json({ id: 30, liked: true, likes: 5, myReaction: '❤️' }))
      })
      expect(onUpdated).not.toHaveBeenCalled()
      expect(onDeleted).not.toHaveBeenCalled()
      expect(feedback).not.toHaveBeenCalled()
      expect(host.querySelectorAll('[data-reaction]')).toHaveLength(0)
    })
  })

  it('filters posts by journey stop across older pages and compares provinces with the viewer', async () => {
    const trip = { id: 'hue', title: 'Hue trip', destination: 'Huế', startDate: '2026-03-01', endDate: '2026-03-04', shared: true, current: false, lookingForCompanion: false }
    const passport = (isOwner: boolean, codes: string[]) => ({ isOwner, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'v1', provincesVisited: 2, provincesTotal: 34, countriesCount: 1, tripsCount: 1, tripsThisMonth: 0,
      provinces: codes.map(code => ({ code, firstVisitedAt: '2026-01-01' })), countries: [], trips: [trip], currentTrip: null, badges: [] })
    const request = vi.fn(async (path: string) => json(path.includes('/trips') ? { trips: [trip], nextCursor: null }
      : path.endsWith('/passports/aki') ? passport(false, ['01', '46']) : path.endsWith('/passports/me') ? passport(true, ['46', '48']) : []))
    const post = (id: number, content = ''): Post => ({ id, author: 'aki', visibility: 'public', content, likes: 0, liked: false, comments: [], createdAt: '2026-01-01' })
    vi.mocked(loadVisitorProfile).mockImplementation(async () => json(profile))
    vi.mocked(loadVisitorPosts).mockResolvedValueOnce(json(Array.from({ length: 15 }, (_, i) => post(30 - i, i === 0 ? '📍 Đại Nội, Huế' : 'x'))))
      .mockResolvedValueOnce(json([post(10, '📍 Cầu Trường Tiền, Huế'), post(9, '📍 Nhà cho thuê')]))
    const session = { sessionId: 'viewer', token: 'session', user: { id: 9, username: 'me', displayName: 'Me' } } as Session
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const scrollTo = Object.getOwnPropertyDescriptor(HTMLElement.prototype, 'scrollTo')
    Object.defineProperty(HTMLElement.prototype, 'scrollTo', { configurable: true, value: vi.fn() })
    const ids = () => [...host.querySelectorAll('[data-reaction]')].map(item => item.getAttribute('data-reaction'))
    try {
      await act(async () => root.render(<SessionContext.Provider value={{ session, sessionRef: { current: session } }}><MemoryRouter><UiLocaleContext.Provider value={{ locale: 'en' }}><VisitorProfile {...props} request={request} /></UiLocaleContext.Provider></MemoryRouter></SessionContext.Provider>))
      await vi.waitFor(() => expect(host.textContent).toContain(createUiTranslator('en')('profile.journeyShared', { count: 1 })))
      await act(async () => host.querySelector<HTMLButtonElement>('[data-slot=profile-journey] li button')?.click())
      expect(ids()).toEqual(['30'])
      await act(async () => host.querySelector<HTMLButtonElement>('#visitor-profile-tab-content .profile-page-more-posts')?.click())
      expect(ids()).toEqual(['30', '10'])
      expect(request.mock.calls.filter(([path]) => path.endsWith('/passports/aki'))).toHaveLength(1)
    } finally {
      await act(async () => root.unmount())
      host.remove()
      if (scrollTo) Object.defineProperty(HTMLElement.prototype, 'scrollTo', scrollTo)
      else Reflect.deleteProperty(HTMLElement.prototype, 'scrollTo')
      vi.unstubAllGlobals()
      vi.resetAllMocks()
    }
  })

})