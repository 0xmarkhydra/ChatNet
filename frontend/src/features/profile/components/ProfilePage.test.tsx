// @vitest-environment jsdom
import { act, type ComponentProps } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import { MemoryRouter } from 'react-router-dom'
import ProfilePage from './ProfilePage'

vi.mock('../../../shared/ui/UserAvatar', () => ({
  default: ({ username, initialsOnly, storyStatus }: { username: string; initialsOnly?: boolean; storyStatus?: string }) => <span data-avatar={username} data-initials-only={initialsOnly} data-story-status={storyStatus} />,
}))
vi.mock('./ProfileMediaGallery', () => ({ default: () => <div>Media gallery</div> }))

const defaultProps: ComponentProps<typeof ProfilePage> = {
  username: 'trung', displayName: 'Trung', coverSet: false, avatarSet: false, editBusy: false,
  friends: [], posts: [], pendingPost: null, postsBusy: false, postsError: '',
  hasMorePosts: false, postCards: () => null, profileNote: null,
  onEditProfile: () => {}, onChangeAvatar: () => {}, onChangeCover: () => {},
  onCreatePost: () => {}, onCreateMediaPost: () => {}, onCreateStory: () => {}, onCheckIn: () => {},
  onReloadPosts: () => {}, onLoadMorePosts: () => {}, onViewFriend: () => {},
  onOpenContacts: () => {}, onOpenPost: () => {},
}

describe('own profile navigation and composer', () => {
  it('switches tabs, maintains a sliding indicator and opens the shared post prompt', async () => {
    const environment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previous = environment.IS_REACT_ACT_ENVIRONMENT
    environment.IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const onCreatePost = vi.fn()
    const onCreateStory = vi.fn()
    const onChangeAvatar = vi.fn()
    try {
      await act(async () => root.render(<MemoryRouter><ProfilePage
        username="trung" displayName="Trung" coverSet={false} avatarSet={false} editBusy={false}
        friends={[{ id: 2, username: 'friend', displayName: 'Bạn bè', online: true, status: 'accepted', updatedAt: '' }]} posts={[]} pendingPost={null} postsBusy={false} postsError=""
        hasMorePosts={false} postCards={() => null} profileNote={null}
        highlights={<section aria-label="Tin nổi bật" />}
        onEditProfile={() => {}} onChangeAvatar={onChangeAvatar} onChangeCover={() => {}}
        onCreatePost={onCreatePost} onCreateMediaPost={() => {}} onCreateStory={onCreateStory} onCheckIn={() => {}}
        onReloadPosts={() => {}} onLoadMorePosts={() => {}}
        onViewFriend={() => {}} onOpenContacts={() => {}} onOpenPost={() => {}}
      /></MemoryRouter>))
      expect(host.querySelector('.profile-page-friend-tiles [data-avatar="friend"]')?.getAttribute('data-story-status')).toBe('none')
      const identityRow = host.querySelector('.profile-page-hero-bottom')
      expect(identityRow?.querySelector('.profile-page-avatar-wrap')).not.toBeNull()
      expect(identityRow?.querySelector('.profile-page-identity-text')).not.toBeNull()
      expect(identityRow?.querySelector('.profile-page-hero-actions')).not.toBeNull()
      const info = host.querySelector('.profile-page-about')
      expect(info?.querySelector('h2')?.textContent).toBe('Thông tin cá nhân')
      expect(info?.nextElementSibling?.getAttribute('aria-label')).toBe('Tin nổi bật')
      expect(host.querySelector('.profile-page-main [aria-label="Tin nổi bật"]')).toBeNull()
      await act(async () => {
        host.querySelector<HTMLButtonElement>('.profile-page-hero-actions button[aria-haspopup="menu"]')?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
      })
      const story = [...document.querySelectorAll<HTMLElement>('[role="menuitem"]')].find(item => item.textContent === 'Thêm vào tin')
      await act(async () => story?.click())
      expect(onCreateStory).toHaveBeenCalledOnce()

      const avatar = host.querySelector<HTMLButtonElement>('button[aria-label="Tùy chọn ảnh đại diện"]')
      async function openAvatarMenu() {
        await act(async () => {
          avatar?.focus()
          avatar?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
        })
        return [...document.querySelectorAll<HTMLElement>('[role="menuitem"]')]
      }
      const choices = await openAvatarMenu()
      expect(choices.map(item => item.textContent)).toEqual(['Xem ảnh đại diện', 'Đổi ảnh đại diện'])
      await act(async () => choices[0]?.click())
      expect(document.querySelector('[role="dialog"]')?.textContent).toContain('Bạn chưa có ảnh đại diện.')
      await act(async () => document.querySelector<HTMLButtonElement>('[aria-label="Đóng hộp thoại"]')?.click())
      await vi.waitFor(() => {
        expect(document.querySelector('[role="dialog"]')).toBeNull()
        expect(document.activeElement).toBe(avatar)
      })
      const previewAgain = await openAvatarMenu()
      await act(async () => previewAgain[0]?.click())
      const preview = document.querySelector('[role="dialog"]')
      expect(preview?.querySelector('[data-initials-only="true"]')).not.toBeNull()
      const addPhoto = [...(preview?.querySelectorAll('button') ?? [])].find(button => button.textContent?.includes('Thêm ảnh đại diện'))
      expect(addPhoto).toBeDefined()
      await act(async () => addPhoto?.click())
      await vi.waitFor(() => {
        expect(document.querySelector('[role="dialog"]')).toBeNull()
        expect(onChangeAvatar).toHaveBeenCalledWith(avatar)
      })
      const reopened = await openAvatarMenu()
      expect(reopened[1]?.textContent).toBe('Đổi ảnh đại diện')
      await act(async () => reopened[1]?.click())
      expect(onChangeAvatar).toHaveBeenCalledTimes(2)
      const tabbar = host.querySelector('.profile-page-tabbar')
      expect(tabbar?.querySelector('.profile-page-tab-indicator')).not.toBeNull()
      expect(tabbar?.parentElement?.parentElement?.classList.contains('profile-page')).toBe(true)
      expect(host.querySelector('.profile-page-hero')?.contains(tabbar)).toBe(false)
      expect(tabbar?.classList.contains('is-measured')).toBe(true)
      expect(host.textContent).toContain('Bạn đang nghĩ gì?')
      expect(host.querySelectorAll('[aria-label="Tạo nội dung mới"]')).toHaveLength(1)
      const prompt = Array.from(host.querySelectorAll<HTMLButtonElement>('button')).find(button => button.textContent?.includes('đang nghĩ gì'))
      await act(async () => prompt?.click())
      expect(onCreatePost).toHaveBeenCalledOnce()
      expect(host.querySelector('#profile-page-tab-posts')?.getAttribute('aria-selected')).toBe('true')
      const journey = host.querySelector<HTMLButtonElement>('#profile-page-tab-travel')
      expect(journey?.textContent).toBe('Hành trình')
      expect(host.querySelector('#profile-page-tab-content')?.textContent).not.toContain('Bộ sưu tập')
      const coverBefore = host.querySelector('.profile-page-cover')
      expect(coverBefore).not.toBeNull()
      await act(async () => journey?.click())
      expect(host.querySelector('.profile-page-cover')).toBe(coverBefore)
      expect(host.querySelector('.profile-page-aside')).toBeNull()
      expect(journey?.getAttribute('aria-selected')).toBe('true')
      expect(host.querySelector('#profile-page-tab-content')?.textContent).toContain('Bộ sưu tập')
      expect(host.querySelector('#profile-page-tab-content')?.textContent).toContain('Tổng kết năm')
      expect(host.querySelector('[data-slot="profile-timeline"]')).toBeNull()
      await act(async () => host.querySelector<HTMLButtonElement>('#profile-page-tab-posts')?.click())
      expect(host.querySelector('[data-slot="profile-timeline"]')).not.toBeNull()
      expect(host.querySelector('.profile-page-aside')).not.toBeNull()
      const media = host.querySelector<HTMLButtonElement>('#profile-page-tab-image')
      await act(async () => media?.click())
      expect(media?.getAttribute('aria-selected')).toBe('true')
      expect(host.textContent).toContain('Media gallery')
      const video = host.querySelector<HTMLButtonElement>('#profile-page-tab-video')
      await act(async () => video?.click())
      expect(video?.getAttribute('aria-selected')).toBe('true')
      expect(media?.getAttribute('aria-selected')).toBe('false')
      await act(async () => host.querySelector<HTMLButtonElement>('#profile-page-tab-friends')?.click())
      expect(host.querySelector('.profile-page-friends [data-avatar="friend"]')?.getAttribute('data-story-status')).toBe('none')
    } finally {
      await act(async () => root.unmount())
      host.remove()
      environment.IS_REACT_ACT_ENVIRONMENT = previous
    }
  })
})

it('shows post loading skeleton before empty state', async () => {
  const environment = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
  const previous = environment.IS_REACT_ACT_ENVIRONMENT
  environment.IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  try {
    await act(async () => root.render(<MemoryRouter><ProfilePage {...defaultProps} postsBusy /></MemoryRouter>))
    const loading = host.querySelector('.profile-page-main [role="status"][aria-busy="true"]')
    expect(loading).not.toBeNull()
    expect(loading?.querySelector('[aria-hidden="true"]')).not.toBeNull()
    expect(host.querySelector('.profile-page-blank')).toBeNull()

    await act(async () => root.render(<MemoryRouter><ProfilePage {...defaultProps} /></MemoryRouter>))
    expect(host.querySelector('.profile-page-main [role="status"][aria-busy="true"]')).toBeNull()
    expect(host.querySelector('.profile-page-blank')).not.toBeNull()
  } finally {
    await act(async () => root.unmount())
    host.remove()
    environment.IS_REACT_ACT_ENVIRONMENT = previous
  }
})

it('shows gallery errors and retry instead of a misleading empty gallery', async () => {
  const env = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
  const previous = env.IS_REACT_ACT_ENVIRONMENT
  env.IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onReloadPosts = vi.fn()
  try {
    await act(async () => root.render(<MemoryRouter><ProfilePage {...defaultProps} postsError="Network error" onReloadPosts={onReloadPosts} /></MemoryRouter>))
    await act(async () => host.querySelector<HTMLButtonElement>('#profile-page-tab-image')?.click())
    const panel = host.querySelector('#profile-page-tab-content')!
    expect(panel.querySelector('[role="alert"]')?.textContent).toContain('Network error')
    expect(panel.textContent).not.toContain('Media gallery')
    await act(async () => panel.querySelector<HTMLButtonElement>('[role="alert"] button')?.click())
    expect(onReloadPosts).toHaveBeenCalledOnce()
    await act(async () => root.render(<MemoryRouter><ProfilePage {...defaultProps} onReloadPosts={onReloadPosts} /></MemoryRouter>))
    expect(panel.querySelector('[role="alert"]')).toBeNull()
    expect(panel.textContent).toContain('Media gallery')
  } finally {
    await act(async () => root.unmount())
    host.remove()
    env.IS_REACT_ACT_ENVIRONMENT = previous
  }
})