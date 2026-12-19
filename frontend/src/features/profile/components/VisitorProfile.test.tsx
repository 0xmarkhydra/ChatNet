// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter } from 'react-router-dom'
import { describe, expect, it, vi } from 'vitest'
import VisitorProfile from './VisitorProfile'
import { loadVisitorPosts, loadVisitorProfile } from '../api/profile'

vi.mock('../api/profile', () => ({
  loadVisitorProfile: vi.fn(),
  loadVisitorPosts: vi.fn(),
  reactToVisitorPost: vi.fn(),
}))
vi.mock('./VisitorProfileHero', () => ({ default: ({ profile }: { profile: { username: string } }) => <div data-testid="visitor-hero">Hồ sơ @{profile.username}</div> }))
vi.mock('../../feed/components/FeedPostCard', () => ({ default: ({ post }: { post: { id: number } }) => <div>Bài {post.id}</div> }))

describe('VisitorProfile session isolation', () => {
  it('hides the old profile synchronously on username change and ignores late requests', async () => {
    const globalAct = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previousAct = globalAct.IS_REACT_ACT_ENVIRONMENT
    globalAct.IS_REACT_ACT_ENVIRONMENT = true
    const element = document.createElement('div')
    document.body.append(element)
    const root = createRoot(element)
    const profilePending = new Map<string, (value: Response) => void>()
    vi.mocked(loadVisitorProfile).mockImplementation(async (_request, username) =>
      new Promise<Response>(resolve => { profilePending.set(username, resolve) }))
    vi.mocked(loadVisitorPosts).mockResolvedValue(new Response('[]'))
    const props = {
      request: async () => new Response('[]'),
      currentUser: 'me',
      token: 'session',
      targetLanguage: 'vi',
      relationship: () => 'none',
      friendBusy: null,
      onFriend: async () => {},
      onRemoveFriend: async () => {},
      onMessage: async () => {},
      onClose: () => {},
      onPostOpen: () => {},
      onReactionUsers: () => {},
      onUpdated: () => {},
      updates: [] as [],
      onDeleted: () => {},
      feedback: () => {},
    } as const
    try {
      await act(async () => root.render(<MemoryRouter><VisitorProfile {...props} username="alice" /></MemoryRouter>))
      await act(async () => profilePending.get('alice')?.(new Response(JSON.stringify({ id: 1, username: 'alice' }))))
      expect(element.textContent).toContain('Hồ sơ @alice')
      await act(async () => root.render(<MemoryRouter><VisitorProfile {...props} username="bob" /></MemoryRouter>))
      expect(element.textContent).not.toContain('Hồ sơ @alice')
      expect(element.textContent).not.toContain('Hồ sơ @bob')
      await act(async () => profilePending.get('bob')?.(new Response(JSON.stringify({ id: 2, username: 'bob' }))))
      expect(element.textContent).toContain('Hồ sơ @bob')
    } finally {
      await act(async () => root.unmount())
      element.remove()
      globalAct.IS_REACT_ACT_ENVIRONMENT = previousAct
      vi.clearAllMocks()
    }
  })
})
describe('VisitorProfile data-driven sections', () => {
  it('keeps media tabs available and separates images from videos', async () => {
    const environment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previous = environment.IS_REACT_ACT_ENVIRONMENT
    environment.IS_REACT_ACT_ENVIRONMENT = true
    const element = document.createElement('div')
    document.body.append(element)
    const root = createRoot(element)
    const props = {
      username: 'alice', request: async () => new Response('[]'), currentUser: 'me', token: 'session',
      targetLanguage: 'vi', relationship: () => 'none', friendBusy: null,
      onFriend: async () => {}, onRemoveFriend: async () => {}, onMessage: async () => {},
      onClose: () => {}, onPostOpen: vi.fn(), onReactionUsers: () => {},
      onUpdated: () => {}, updates: [] as [], onDeleted: () => {}, feedback: () => {},
    }
    try {
      vi.mocked(loadVisitorProfile).mockResolvedValue(new Response(JSON.stringify({
        id: 1, username: 'alice', displayName: 'Alice', allowFriendRequests: true,
        avatarSet: false, coverSet: false, updatedAt: '2026-01-01',
      })))
      vi.mocked(loadVisitorPosts).mockResolvedValue(new Response('[]'))
      await act(async () => root.render(<MemoryRouter><VisitorProfile {...props} /></MemoryRouter>))
      expect(element.textContent).toContain('Bài viết')
      expect(element.querySelector('.profile-page-tabbar [role="tab"][aria-selected="true"]')?.textContent).toBe('Hành trình')
      expect([...element.querySelectorAll('.profile-page-tabbar [role="tab"]')].slice(0, 2).map(tab => tab.textContent)).toEqual(['Bài viết', 'Hành trình'])
      expect(element.querySelector('#visitor-profile-tab-places')?.textContent).toBe('Địa điểm')
      expect(element.querySelector('.profile-page-hero + dl')).toBeNull()
      const journey = element.querySelector<HTMLButtonElement>('#visitor-profile-tab-travel')
      expect(journey?.textContent).toBe('Hành trình')
      const heroBefore = element.querySelector('[data-testid=visitor-hero]')
      expect(heroBefore).not.toBeNull()
      await act(async () => journey?.click())
      expect(element.querySelector('[data-testid=visitor-hero]')).toBe(heroBefore)
      expect(element.querySelector('.profile-page-aside')).toBeNull()
      expect(journey?.getAttribute('aria-selected')).toBe('true')
      expect(element.querySelector('#visitor-profile-tab-content')?.textContent).toContain('Bộ sưu tập')
      await act(async () => element.querySelector<HTMLButtonElement>('#visitor-profile-tab-posts')?.click())
      expect(element.querySelector('#visitor-profile-tab-posts')?.getAttribute('aria-selected')).toBe('true')
      expect(element.querySelector('.profile-page-aside .profile-page-about h2')?.textContent).toBe('Thông tin cá nhân')
      expect(element.querySelector('.profile-page-main[role="tabpanel"]')).not.toBeNull()
      expect(element.textContent).not.toContain('Chỉnh sửa thông tin')
      expect(element.textContent).not.toContain('Email chỉ hiển thị với bạn')
      expect(element.querySelector('#visitor-profile-tab-image')).not.toBeNull()
      expect(element.querySelector('#visitor-profile-tab-video')).not.toBeNull()
      expect(element.textContent).not.toContain('Giới thiệu')
      expect(element.textContent).not.toContain('Bạn chung')
      expect(element.textContent).not.toContain('Khoảnh khắc nổi bật')
      expect(element.querySelector('[aria-label="Tùy chọn trang cá nhân"]')).toBeNull()

      vi.mocked(loadVisitorProfile).mockResolvedValue(new Response(JSON.stringify({
        id: 1, username: 'alice', displayName: 'Alice', city: 'Hà Nội', allowFriendRequests: true,
        avatarSet: false, coverSet: false, updatedAt: '2026-01-01',
      })))
      vi.mocked(loadVisitorPosts).mockResolvedValue(new Response(JSON.stringify([{
        id: 4, author: 'alice', content: 'Ảnh', comments: [], liked: false, likes: 0,
        createdAt: '2026-01-01', attachments: [{
          kind: 'image', storageRef: 'image-1', name: 'Ảnh thật', sizeBytes: 20,
          contentType: 'image/jpeg', url: '/media/real.jpg',
        }, {
          kind: 'video', storageRef: 'video-1', name: 'Video thật', sizeBytes: 30,
          contentType: 'video/mp4', url: '/media/real.mp4',
        }],
      }])))
      await act(async () => root.render(<MemoryRouter><VisitorProfile {...props} token="new-session" /></MemoryRouter>))
      expect(element.querySelector('#visitor-profile-tab-image')).not.toBeNull()
      expect(element.querySelector('#visitor-profile-tab-video')).not.toBeNull()
      expect(element.textContent).toContain('Giới thiệu')
      const tab = [...element.querySelectorAll('button')].find(button => button.textContent === 'Ảnh' && button.getAttribute('role') === 'tab')
      await act(async () => tab?.click())
      expect(element.querySelector('.visitor-media-grid img')?.getAttribute('src')).toBe('/media/real.jpg')
      expect(element.querySelector('.visitor-media-grid video')).toBeNull()
      await act(async () => element.querySelector<HTMLButtonElement>('#visitor-profile-tab-video')?.click())
      expect(element.querySelector('.visitor-media-grid video')?.getAttribute('src')).toBe('/media/real.mp4')
      expect(element.querySelector('.visitor-media-grid img')).toBeNull()
      await act(async () => root.render(<MemoryRouter><VisitorProfile {...props} token="new-session" mobile /></MemoryRouter>))
      expect(element.querySelector('[aria-label="Tải lại hồ sơ"]')).toBeNull()
      expect(element.textContent).not.toContain('Chỉnh sửa thông tin')
      const all = [...element.querySelectorAll('button')].find(button => button.textContent === 'Bài viết')
      await act(async () => all?.click())
      expect(element.textContent).toContain('Xem nhanh')
      expect(element.textContent).not.toContain('Email chỉ hiển thị với bạn')
    } finally {
      await act(async () => root.unmount())
      element.remove()
      environment.IS_REACT_ACT_ENVIRONMENT = previous
      vi.clearAllMocks()
    }
  })
})