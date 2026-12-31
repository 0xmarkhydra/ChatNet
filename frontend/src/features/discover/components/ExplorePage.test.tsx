// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, useLocation } from 'react-router-dom'
import { afterEach, expect, it, vi } from 'vitest'
import ExplorePage from './ExplorePage'
import ExplorePosts from './ExplorePosts'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { getCurrentPositionSmart } from '../lib/geolocation'

vi.mock('../lib/geolocation', () => ({ getCurrentPositionSmart: vi.fn(async () => ({ coords: { latitude: 21, longitude: 105 } })), geolocationErrorMessage: vi.fn(async () => 'Không lấy được vị trí') }))
import type { DiscoverSectionProps } from '../types'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
const roots: Array<() => Promise<void>> = []
afterEach(async () => {
  for (const cleanup of roots.splice(0)) await cleanup()
  document.body.innerHTML = ''
  vi.clearAllMocks()
})

function RouteLocation() {
  const location = useLocation()
  return <output data-testid="route">{location.pathname + location.search}</output>
}

function mount(request: DiscoverSectionProps['request'], route = '/discover', locale = 'vi') {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const props: DiscoverSectionProps = {
    request, sessionId: 'session-a', interpretation: { accountId: 1, initialTarget: 'vi' }, actOnFriend: vi.fn(async () => {}),
    findNearby: vi.fn(async () => {}), friendActionBusy: null,
    friendRelationship: () => 'none', globalSearch: '',
    nearbyBusy: false, nearbyRadiusKm: 5, nearbyResultRadiusKm: 5,
    nearbyScanning: false, nearbyUntil: 0, nearbyUsers: [],
    setGlobalSearch: vi.fn(), setNearbyRadiusKm: vi.fn(), stopNearby: vi.fn(async () => {}),
  }
  let currentLocale = locale
  const Test = () => <UiLocaleContext.Provider value={{ locale: currentLocale }}><MemoryRouter initialEntries={[route]}>
    <ExplorePage {...props} /><RouteLocation />
  </MemoryRouter></UiLocaleContext.Provider>
  roots.push(async () => { await act(async () => root.unmount()) })
  const render = async () => {
    await act(async () => root.render(<Test />))
  }
  const rerender = render
  return { host, props, render, rerender, setLocale: async (next: string) => { currentLocale = next; await render() },
    route: () => host.querySelector('[data-testid="route"]')?.textContent,
    button: (label: string) => [...host.querySelectorAll('button')].find(button => button.textContent?.trim() === label),
  }
}

const ok = (items: unknown[]) => ({ ok: true, json: async () => items }) as Response

it('renders truthful empty states and never fabricates featured content or hashtags', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  expect(view.host.textContent).toContain('Bắt đầu khám phá Sovo')
  expect(view.host.textContent).toContain('Hai bước giúp bạn kết nối nhanh nhất.')
  expect(view.host.textContent).toContain('Chưa có cộng đồng công khai nào')
  expect(view.host.textContent).not.toContain('Nội dung nổi bật')
  expect(view.host.textContent).not.toContain('hashtag')
  expect(view.host.textContent).not.toContain('Đang được quan tâm')
  expect(view.host.querySelector('.explore-rail .explore-people')).toBeNull()
  expect(view.host.querySelector('.explore-rail .explore-near')).not.toBeNull()
  expect(view.host.querySelector('.explore-communities')).toBeNull()
  expect(view.host.querySelector('.explore-topics')).toBeNull()
  await act(async () => view.button('Mọi người')?.click())
  expect(view.host.textContent).toContain('Chưa có gợi ý kết nối')
})

it('puts communities in the main column and people plus nearby card in the rail', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 4, name: 'Cộng đồng công khai', visibility: 'public', memberCount: 12 },
  ])))
  view.props.nearbyUsers = [{ id: 23, username: 'an123', displayName: 'Bạn An', online: true }]
  await view.render()
  expect(view.host.querySelector('.explore-main-column .explore-communities')).not.toBeNull()
  expect(view.host.querySelector('.explore-rail .explore-people')).not.toBeNull()
  expect(view.host.querySelector('.explore-rail .explore-near')).not.toBeNull()
  await act(async () => view.button('Tìm người quanh bạn')?.click())
  expect(view.route()).toBe('/discover?tab=recent')
  expect(view.props.findNearby).not.toHaveBeenCalled()
  await act(async () => { await import('./NearbyExplorer') })
  const visibility = view.host.querySelector<HTMLInputElement>('[role="switch"]')
  expect(visibility?.checked).toBe(false)
  await act(async () => visibility?.click())
  expect(view.props.findNearby).toHaveBeenCalledTimes(1)
  expect(view.props.setGlobalSearch).toHaveBeenCalledWith('')
  expect(view.host.querySelector('.explore-content-layout')).toBeNull()
})

it('uses a single column without the rail on dedicated tabs', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 4, name: 'Cộng đồng công khai', visibility: 'public', memberCount: 12 },
  ])))
  await view.render()
  await act(async () => view.button('Cộng đồng')?.click())
  expect(view.host.querySelector('.explore-content-layout-single .explore-communities')).not.toBeNull()
  expect(view.host.querySelector('.explore-rail')).toBeNull()
  await act(async () => view.button('Mọi người')?.click())
  expect(view.host.querySelector('.explore-main-column .explore-people')).not.toBeNull()
  expect(view.host.querySelector('.explore-rail')).toBeNull()
})

it('updates tab URL and removes tab param when selecting all', async () => {
  const view = mount(vi.fn(async () => ok([])), '/discover?source=menu')
  await view.render()
  await act(async () => view.button('Cộng đồng')?.click())
  expect(view.route()).toBe('/discover?source=menu&tab=communities')
  await act(async () => view.button('Tất cả')?.click())
  expect(view.route()).toBe('/discover?source=menu')
})


it('shows nearby users and dispatches existing friend action', async () => {
  const view = mount(vi.fn(async () => ok([])), '/discover?tab=people')
  view.props.nearbyUsers = [{
    id: 23, username: 'an123', displayName: 'Bạn An', online: true,
  }]
  await view.render()
  expect(view.host.textContent).toContain('Bạn An')
  expect(view.host.textContent).toContain('@an123')
  await act(async () => view.button('Kết bạn')?.click())
  expect(view.props.actOnFriend).toHaveBeenCalledWith(view.props.nearbyUsers[0])
})

it('clears previous account communities and pending join feedback on session change', async () => {
  let resolveB!: (value: Response) => void
  const pendingB = new Promise<Response>(resolve => { resolveB = resolve })
  let communityRequests = 0
  const request = vi.fn((path: string) => path.startsWith('/api/groups/public')
    ? ++communityRequests === 1
      ? Promise.resolve(ok([{ id: 1, name: 'Nhóm của tài khoản A', visibility: 'public', memberCount: 4 }]))
      : pendingB
    : Promise.resolve(ok([])))
  const view = mount(request, '/discover?tab=communities')
  await view.render()
  expect(view.host.textContent).toContain('Nhóm của tài khoản A')
  view.props.sessionId = 'session-b'
  await view.rerender()
  expect(view.host.textContent).not.toContain('Nhóm của tài khoản A')
  const skeletons = view.host.querySelectorAll('.explore-skeleton')
  expect(skeletons).toHaveLength(3)
  for (const skeleton of skeletons) {
    expect(skeleton.classList.contains('motion-reduce:animate-none')).toBe(true)
    expect(skeleton.classList.contains('motion-reduce:animate-none!')).toBe(false)
    expect(skeleton.getAttribute('aria-hidden')).toBe('true')
  }
  await act(async () => resolveB(ok([
    { id: 2, name: 'Nhóm của tài khoản B', visibility: 'public', memberCount: 2 },
  ])))
  expect(view.host.textContent).toContain('Nhóm của tài khoản B')
  expect(view.host.textContent).not.toContain('Nhóm của tài khoản A')
})

it('resets join message and error state on account switch', async () => {
  let publicFetches = 0
  const request = vi.fn((path: string) => path.endsWith('/join')
    ? Promise.resolve({ ok: true, json: async () => ({ status: 'requested' }) } as Response)
    : path.startsWith('/api/groups/public')
      ? Promise.resolve(++publicFetches === 1
        ? ok([{ id: 3, name: 'Nhóm cũ', visibility: 'public' }])
        : { ok: false, status: 500 } as Response)
      : Promise.resolve(ok([])))
  const view = mount(request, '/discover?tab=communities')
  await view.render()
  await act(async () => view.button('Tham gia')?.click())
  expect(view.host.textContent).toContain('Đã gửi yêu cầu')
  view.props.sessionId = 'session-b'
  await view.rerender()
  expect(view.host.textContent).not.toContain('Đã gửi yêu cầu')
  expect(view.host.textContent).toContain('Không tải được cộng đồng')
  view.props.sessionId = 'session-c'
  const never = new Promise<Response>(() => {})
  request.mockReturnValueOnce(never)
  await view.rerender()
  expect(view.host.textContent).not.toContain('Không tải được cộng đồng')
  expect(view.host.textContent).not.toContain('Nhóm cũ')
})

it('does not repeat public-group fetch when switching all and communities without leaving discovery', async () => {
  const request = vi.fn(async (_path: string) => ok([]))
  const view = mount(request)
  await view.render()
  await act(async () => view.button('Cộng đồng')?.click())
  await act(async () => view.button('Tất cả')?.click())
  expect(request.mock.calls.filter(([path]) => String(path).startsWith('/api/groups/public'))).toHaveLength(1)
})

it('shows API error and retries safely', async () => {
  let publicFetches = 0
  const request = vi.fn((path: string) => path.startsWith('/api/groups/public')
    ? Promise.resolve(++publicFetches === 1
      ? { ok: false, status: 500 } as Response
      : ok([{ id: 8, name: 'Nhóm thật', visibility: 'public', description: '', memberCount: 7 }]))
    : Promise.resolve(ok([])))
  const view = mount(request, '/discover?tab=communities')
  await view.render()
  expect(view.host.textContent).toContain('Không tải được cộng đồng công khai')
  await act(async () => view.button('Thử lại')?.click())
  expect(view.host.textContent).toContain('Nhóm thật')
  expect(view.host.textContent).toContain('7 thành viên')
})

it('preserves public-group join semantics and does not invent other groups', async () => {
  const request = vi.fn(async (path: string) => path.endsWith('/join')
    ? ({ ok: true, json: async () => ({ status: 'requested' }) } as Response)
    : ok([{ id: 5, name: 'Cộng đồng thực', visibility: 'public', description: '', memberCount: 2 }]))
  const view = mount(request, '/discover?tab=communities')
  await view.render()
  await act(async () => view.button('Tham gia')?.click())
  expect(view.host.textContent).toContain('Đã gửi yêu cầu, đang chờ quản trị viên duyệt')
  expect(request).toHaveBeenCalledWith('/api/groups/5/join', { method: 'POST' })
})
it('derives unique topic chips from loaded community data and filters without requesting again', async () => {
  const request = vi.fn(async (_path: string) => ok([
    { id: 1, name: 'Nhóm Ảnh', topic: 'Ảnh', visibility: 'public' },
    { id: 2, name: 'Nhóm Sách', topic: 'Sách', visibility: 'public' },
    { id: 3, name: 'Nhóm Ảnh khác', topic: 'Ảnh', visibility: 'public' },
    { id: 4, name: 'Nhóm không chủ đề', topic: '', visibility: 'public' },
  ]))
  const view = mount(request)
  await view.render()
  const chips = [...view.host.querySelectorAll<HTMLButtonElement>('.explore-topic-list button')]
  expect(chips.map(chip => chip.textContent)).toEqual(['Ảnh', 'Sách'])
  expect(view.host.querySelectorAll('.explore-community-card:not(.explore-skeleton)')).toHaveLength(4)
  await act(async () => chips[0].click())
  expect(chips[0].getAttribute('aria-pressed')).toBe('true')
  expect(view.host.querySelectorAll('.explore-community-card:not(.explore-skeleton)')).toHaveLength(2)
  expect(view.host.textContent).not.toContain('Nhóm Sách')
  await act(async () => chips[0].click())
  expect(chips[0].getAttribute('aria-pressed')).toBe('false')
  expect(view.host.querySelectorAll('.explore-community-card:not(.explore-skeleton)')).toHaveLength(4)
  expect(request.mock.calls.filter(([path]) => String(path).startsWith('/api/groups/public'))).toHaveLength(1)
})

it('hides topic chips when no topic exists in real community data', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 2, name: 'Không phân loại', topic: ' ', visibility: 'public' },
  ])))
  await view.render()
  expect(view.host.querySelector('.explore-topics')).toBeNull()
  expect(view.host.querySelector('.explore-get-started')).toBeNull()
})

it('does not show empty-state guide during initial loading or on API error', async () => {
  const pending = new Promise<Response>(() => {})
  const loading = mount(vi.fn(async () => pending))
  await loading.render()
  expect(loading.host.querySelector('.explore-get-started')).toBeNull()
  expect(loading.host.querySelectorAll('.explore-skeleton')).toHaveLength(3)
  const failure = mount(vi.fn(async () => ({ ok: false, status: 500 } as Response)))
  await failure.render()
  expect(failure.host.querySelector('.explore-get-started')).toBeNull()
  expect(failure.host.textContent).toContain('Không tải được cộng đồng công khai')
  expect(failure.button('Thử lại')).toBeDefined()
})

it('shows the guide only when communities and people are both empty', async () => {
  const empty = mount(vi.fn(async () => ok([])))
  await empty.render()
  expect(empty.host.querySelectorAll('.explore-step')).toHaveLength(2)
  expect(empty.host.textContent).not.toContain('Ba bước')
  expect(empty.host.textContent).not.toContain('Sao chép liên kết mời')
  const withPeople = mount(vi.fn(async () => ok([])))
  withPeople.props.nearbyUsers = [{ id: 4, username: 'near', displayName: 'Bạn Gần', online: true }]
  await withPeople.render()
  expect(withPeople.host.querySelector('.explore-get-started')).toBeNull()
  expect(withPeople.host.querySelector('.explore-rail .explore-person')).not.toBeNull()
  const withCommunity = mount(vi.fn(async () => ok([
    { id: 1, name: 'Nhóm thật', visibility: 'public', topic: 'Thật' },
  ])))
  await withCommunity.render()
  expect(withCommunity.host.querySelector('.explore-get-started')).toBeNull()
  expect(withCommunity.host.textContent).toContain('Nhóm thật')
})

it('navigation opens the community, post and nearby views without implicit GPS sharing', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  await act(async () => view.button('Cộng đồng')?.click())
  expect(view.route()).toBe('/discover?tab=communities')
  await act(async () => view.button('Tất cả')?.click())
  await act(async () => view.button('Bài viết')?.click())
  expect(view.route()).toBe('/discover?tab=posts')
  const nearby = mount(vi.fn(async () => ok([])))
  await nearby.render()
  await act(async () => nearby.button('Quanh bạn')?.click())
  expect(nearby.route()).toBe('/discover?tab=recent')
  expect(nearby.props.findNearby).not.toHaveBeenCalled()
})

it('guide buttons navigate to the correct tabs and keep the nearby rail on All', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  expect(view.host.querySelector('.explore-rail .explore-near')).not.toBeNull()
  await act(async () => view.button('Xem cộng đồng')?.click())
  expect(view.route()).toBe('/discover?tab=communities')
  expect(view.host.querySelector('.explore-rail')).toBeNull()
  await act(async () => view.button('Tất cả')?.click())
  await act(async () => view.button('Tìm người quanh bạn')?.click())
  expect(view.route()).toBe('/discover?tab=recent')
})

it('does not render fictional member counts or unused trending sections', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 8, name: 'Chưa có số liệu', topic: '', visibility: 'public' },
  ])))
  await view.render()
  expect(view.host.textContent).toContain('Chưa có số liệu')
  expect(view.host.textContent).not.toContain('thành viên')
  expect(view.host.querySelector('.explore-trending')).toBeNull()
  expect(view.host.querySelector('.explore-featured-posts')).toBeNull()
  expect(view.host.querySelector('.explore-visually-hidden')?.textContent).toBe('Khám phá')
})

it('shows all communities only after using the View All action', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 1, name: 'Hội sách', topic: 'Sách', visibility: 'public' },
  ])))
  await view.render()
  await act(async () => view.button('Xem tất cả')?.click())
  expect(view.route()).toBe('/discover?tab=communities')
  expect(view.host.querySelector('.explore-rail')).toBeNull()
  expect(view.host.querySelector('.explore-community-card')).not.toBeNull()
})
it('ignores malformed community topics without hiding valid public communities', async () => {
  const view = mount(vi.fn(async () => ok([
    { id: 1, name: 'Nhóm thiếu topic', visibility: 'public', topic: 123 },
    { id: 2, name: 'Nhóm topic hợp lệ', visibility: 'public', topic: 'Âm nhạc' },
  ])))
  await view.render()
  expect(view.host.textContent).toContain('Nhóm thiếu topic')
  expect([...view.host.querySelectorAll('.explore-topic-list button')].map(chip => chip.textContent)).toEqual(['Âm nhạc'])
})

it('loads real suggestions without location and supports friend actions', async () => {
  const user = { id: 41, username: 'linh', displayName: 'Bạn Linh', online: false, mutualGroups: 3 }
  const request = vi.fn(async (path: string) => ok(path === '/api/users/suggestions' ? [user] : []))
  const view = mount(request, '/discover?tab=people')
  await view.render()
  expect(view.host.textContent).toContain('Bạn Linh')
  expect(view.host.textContent).toContain('Nhóm chung · 3')
  expect(view.props.findNearby).not.toHaveBeenCalled()
  await act(async () => view.button('Kết bạn')?.click())
  expect(view.props.actOnFriend).toHaveBeenCalledWith(user)
})

it('only searches by location after consent and shows public posts within the selected radius', async () => {
  const posts = [
    { id: 42, author: 'linh', content: 'Bài viết thật', visibility: 'public', distanceMeters: 1200 },
    { id: 43, author: 'linh', content: 'Riêng tư', visibility: 'private', distanceMeters: 100 },
    { id: 44, author: 'linh', content: 'Ngoài bán kính', visibility: 'public', distanceMeters: 6000 },
  ]
  const request = vi.fn(async (_path: string, _init?: RequestInit) => ({ ok: true, json: async () => ({ posts, nextCursor: null }) }) as Response)
  const view = mount(request, '/discover?tab=posts')
  await view.render()
  expect(request.mock.calls.map(([path])=>path)).toEqual(['/api/feed/discover/posts?q='])
  expect(request.mock.calls[0][1]?.body).toBeUndefined()
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  await act(async () => view.button('Tìm bài viết gần tôi')?.click())
  expect(request.mock.calls[1]?.[0]).toBe('/api/posts/nearby')
  expect(JSON.parse(String(request.mock.calls[1]?.[1]?.body))).toMatchObject({ latitude: 21, longitude: 105, radiusKm: 5 })
  expect(view.host.textContent).toContain('Bài viết thật')
  await act(async () => view.button('Xem dạng lưới')?.click())
  expect(view.button('Xem danh sách')).toBeDefined()
  expect(request).toHaveBeenCalledTimes(2)
  expect(view.host.textContent).toContain('1,2 km')
  expect(view.host.textContent).not.toContain('Riêng tư')
  expect(view.host.textContent).not.toContain('Ngoài bán kính')
  expect(view.host.querySelector('a[href="/linh/post/42"]')).not.toBeNull()
  const radius = view.host.querySelector<HTMLButtonElement>('button[aria-label="Bán kính bài viết"]')!
  await act(async () => { radius.focus(); radius.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })) })
  const options = Array.from(document.querySelectorAll<HTMLElement>('[role="menuitemradio"]'))
  expect(options.map(option => option.textContent?.trim())).toEqual(['1 km', '5 km', '10 km', '25 km', '50 km'])
  expect(options.find(option => option.textContent?.trim() === '5 km')?.getAttribute('aria-checked')).toBe('true')
  await act(async () => options.find(option => option.textContent?.trim() === '10 km')?.click())
  expect(radius.textContent).toContain('10 km')
  expect(document.querySelector('[role="menu"]')).toBeNull()
  expect(JSON.parse(String(request.mock.calls[2]?.[1]?.body)).radiusKm).toBe(10)
  expect(view.host.textContent).toContain('Ngoài bán kính')
})

it('loads the fixed 10 km feed on open and excludes posts beyond its radius', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  roots.push(async () => { await act(async () => root.unmount()) })
  const request = vi.fn(async (_path: string, _init?: RequestInit) => ({
    ok: true, json: async () => ({ posts: [
      { id: 1, author: 'linh', content: 'Inside radius', visibility: 'public', distanceMeters: 9900 },
      { id: 2, author: 'linh', content: 'Outside radius', visibility: 'public', distanceMeters: 10001 },
    ], nextCursor: null })
  }) as Response)
  await act(async () => root.render(<MemoryRouter><ExplorePosts request={request} preview={false} onViewAll={() => {}} fixedRadiusKm={10} /></MemoryRouter>))
  expect(request.mock.calls[0]?.[0]).toBe('/api/posts/nearby')
  expect(JSON.parse(String(request.mock.calls[0]?.[1]?.body)).radiusKm).toBe(10)
  expect(host.textContent).toContain('Inside radius')
  expect(host.textContent).not.toContain('Outside radius')
  expect(host.querySelector('button[aria-label="Bán kính bài viết"]')).toBeNull()
})

it('paginates nearby posts by distance and id and retries without duplication', async () => {
  const first = Array.from({ length: 15 }, (_, index) => ({ id: 30 - index, author: 'an', content: 'Bài ' + (30 - index), visibility: 'public', distanceMeters: 200 + index * 10 }))
  const last = { id: 15, author: 'an', content: 'Bài xa hơn', visibility: 'public', distanceMeters: 400 }
  const cursor = { id: 16, distanceMeters: 340 }
  let attempts = 0
  const request = vi.fn(async (_path: string, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body))
    if (body.cursor) {
      expect(body.cursor).toEqual(cursor)
      if (++attempts === 1) return { ok: false, status: 500 } as Response
      return { ok: true, json: async () => ({ posts: [last], nextCursor: null }) } as Response
    }
    return { ok: true, json: async () => ({ posts: first, nextCursor: cursor }) } as Response
  })
  const view = mount(request, '/discover?tab=posts')
  await view.render()
  await act(async () => view.button('Tìm bài viết gần tôi')?.click())
  await act(async () => view.button('Tải thêm bài viết')?.click())
  expect(view.host.textContent).toContain('Không tải được bài viết công khai.')
  await act(async () => view.button('Thử lại')?.click())
  expect(view.host.textContent).toContain('Bài xa hơn')
  expect(view.host.querySelectorAll('article')).toHaveLength(16)
  expect(view.button('Tải thêm bài viết')).toBeUndefined()
})

it('does not start sharing location just by opening the recent tab', async () => {
  const view = mount(vi.fn(async () => ok([])), '/discover?tab=recent')
  await view.render()
  expect(view.props.findNearby).not.toHaveBeenCalled()
})

it('opens each discovery category and displays its dedicated content', async () => {
  const request = vi.fn(async (path: string) => {
    if (path.startsWith('/api/groups/public')) return ok([{ id: 1, name: 'Nhóm thử', visibility: 'public' }])
    if (path.startsWith('/api/users/suggestions')) return ok([{ id: 2, username: 'an', displayName: 'Bạn An', online: false }])
    return ok([{ id: 3, author: 'an', content: 'Bài thử', visibility: 'public' }])
  })
  const view = mount(request)
  await view.render()
  for (const [tab, selector] of [
    ['people', '.explore-main-column .explore-people'],
    ['posts', '[aria-labelledby="explore-posts-title"]'],
    ['communities', '.explore-main-column .explore-communities'],
    ['recent', '[aria-label="Khám phá quanh đây"]'],
    ['interpretation', '#explore-feature-title'],
  ] as const) {
    await act(async () => view.button('Tất cả')?.click())
    await act(async () => view.host.querySelector<HTMLButtonElement>(`[data-tab="${tab}"]`)?.click())
    expect(view.route()).toBe(tab === 'interpretation' ? '/discover?interpretation=1' : '/discover?tab=' + tab)
    expect(view.host.querySelector('.explore-tabs [aria-current="page"]')).not.toBeNull()
    if (tab !== 'recent') expect(view.host.querySelector(selector)).not.toBeNull()
  }
  expect(view.props.findNearby).not.toHaveBeenCalled()
})

it('keeps post tab open and explains a missing nearby posts API', async () => {
  const request = vi.fn(async (path: string) => path.startsWith('/api/posts')
    ? ({ ok: false, status: 404 }) as Response
    : ok([]))
  const view = mount(request)
  await view.render()
  await act(async () => view.button('Bài viết')?.click())
  expect(view.route()).toBe('/discover?tab=posts')
  await act(async () => view.button('Tìm bài viết gần tôi')?.click())
  expect(view.host.querySelector('[role="alert"]')?.textContent).toContain('404')
  expect(view.host.querySelector('[role="alert"]')?.textContent).toContain('Máy chủ')
  expect(view.button('Thử lại')).toBeDefined()
})

it('excludes accepted friends from both suggestion and nearby sources and updates when a request is accepted', async () => {
  const person = (id: number, displayName: string) => ({ id, username: 'user' + id, displayName, online: false })
  const view = mount(vi.fn(async (path: string) => ok(path === '/api/users/suggestions' ? [person(1, 'Bạn đã kết nối API'), person(3, 'Lời mời đã gửi'), person(4, 'Người mới')] : [])), '/discover?tab=people')
  view.props.nearbyUsers = [person(2, 'Bạn đã kết nối gần đây'), person(4, 'Người mới'), person(5, 'Lời mời đến')]
  const accepted = new Set([1, 2])
  view.props.friendRelationship = id => accepted.has(id) ? 'accepted' : id === 3 ? 'outgoing' : id === 5 ? 'incoming' : 'none'
  await view.render()
  expect(view.host.textContent).not.toContain('Bạn đã kết nối API')
  expect(view.host.textContent).not.toContain('Bạn đã kết nối gần đây')
  expect(view.host.querySelectorAll('.explore-person')).toHaveLength(3)
  expect(view.button('Nhắn tin')).toBeUndefined()
  expect(view.button('Hủy lời mời')).toBeDefined()
  expect(view.button('Chấp nhận')).toBeDefined()
  accepted.add(5)
  await view.rerender()
  expect(view.host.textContent).not.toContain('Lời mời đến')
  expect(view.host.querySelectorAll('.explore-person')).toHaveLength(2)
  await act(async () => view.button('Tất cả')?.click())
  expect(view.host.textContent).not.toContain('Bạn đã kết nối API')
  expect(view.host.textContent).not.toContain('Bạn đã kết nối gần đây')
})

it('renders nearby post extras as separate metadata and opens a quick view without losing the post list', async () => {
  const post = { id: 42, author: 'linh', content: '👥 Cùng với @an\n😌 Đang cảm thấy bình yên\nMột buổi sáng', visibility: 'public', distanceMeters: 1200, attachments: [{ kind: 'image', name: 'Ảnh núi', url: 'https://example.invalid/mountain.jpg', storageRef: 'mountain', sizeBytes: 123, contentType: 'image/jpeg' }] }
  const request = vi.fn(async () => ({ ok: true, json: async () => ({ posts: [post], nextCursor: null }) }) as Response)
  const view = mount(request, '/discover?tab=posts')
  await view.render()
  await act(async () => view.button('Tìm bài viết gần tôi')?.click())
  const card = view.host.querySelector('article')!
  expect(card.querySelector('.feed-post-extras')?.textContent).toContain('bình yên')
  expect(card.querySelector('.feed-post-extras')?.textContent).toContain('@an')
  expect(card.textContent).toContain('Một buổi sáng')
  expect(card.querySelector('img[alt="Ảnh núi"]')).not.toBeNull()
  expect(card.querySelector('a[href="/linh/post/42"]')).not.toBeNull()
  await act(async () => card.querySelector<HTMLButtonElement>('button[aria-label="Xem bài viết có ảnh Ảnh núi"]')?.click())
  expect(view.route()).toBe('/discover?tab=posts')
  const dialog=document.querySelector('[role=dialog]')!
  expect(dialog.textContent).toContain('Một buổi sáng')
  await act(async()=>dialog.querySelector<HTMLAnchorElement>('a[href="/linh/post/42"]')!.click())
  expect(view.route()).toBe('/linh/post/42')
})

it('localizes discover banner, tabs and nearby post actions for all five languages', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  for (const [locale, heading, tab, action] of [
    ['vi','Hôm nay bạn muốn khám phá gì?','Mọi người','Tìm bài viết gần tôi'],
    ['en','What would you like to discover today?','People','Find posts near me'],
    ['zh','今天想探索什么？','用户','查找我附近的帖子'],
    ['ja','今日は何を発見しますか？','ユーザー','近くの投稿を探す'],
    ['ko','오늘 무엇을 탐색할까요?','사람','내 주변 게시물 찾기'],
  ]) {
    await view.setLocale(locale)
    expect(view.host.querySelector('#explore-feature-title')?.textContent).toBe(heading)
    expect(view.button(tab)).toBeTruthy()
    expect(view.button(action)).toBeTruthy()
    expect(view.props.findNearby).not.toHaveBeenCalled()
  }
})

it('keeps connection actions readable and preserves relationships across locale changes', async () => {
  const view = mount(vi.fn(async () => ok([])), '/discover?tab=people')
  view.props.nearbyUsers = [{ id: 23, username: 'long_username_123456789', displayName: 'Nguyễn An', online: true }, { id: 24, username: 'another_user', displayName: 'Bảo', online: false }]
  view.props.friendRelationship = id => id === 23 ? 'outgoing' : 'none'
  await view.render()
  await view.setLocale('en')
  const cards = Array.from(view.host.querySelectorAll('.explore-person'))
  expect(cards).toHaveLength(2)
  const cancel = cards[0].querySelector('button')!
  const add = cards[1].querySelector('button')!
  expect(cancel.textContent).toBe('Cancel request')
  expect(add.textContent).toBe('Add friend')
  expect(cancel.classList.contains('whitespace-normal')).toBe(true)
  expect(add.classList.contains('w-full')).toBe(true)
  expect(cards[0].textContent).toContain('Nguyễn An')
  expect(cancel.querySelector('svg')?.getAttribute('aria-hidden')).toBe('true')
  await act(async () => cancel.click())
  expect(view.props.actOnFriend).toHaveBeenCalledWith(view.props.nearbyUsers[0])
  await view.setLocale('ja')
  expect(cards[0].querySelector('button')?.textContent).not.toBe('Cancel request')
  expect(view.route()).toBe('/discover?tab=people')
})

it('requests the shared Live Interpretation modal without replacing Explore', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  await act(async () => view.button('Phiên dịch')?.click())
  expect(view.route()).toBe('/discover?interpretation=1')
  expect(view.host.querySelector('#explore-feature-title')).not.toBeNull()
  expect(view.props.findNearby).not.toHaveBeenCalled()
  expect(view.host.querySelector('#ambient-interpretation-title')).toBeNull()
})

it('shows only real catalogue matches and preserves filters across a visit to a place', async () => {
  const place = { id: 'wd-Q190128', name: 'Vịnh Hạ Long', province: 'Quảng Ninh', kind: 'area', latitude: 20.9, longitude: 107, saved: true }
  const other = { ...place, id: 'unknown', name: 'Another place', saved: false }
  const request = vi.fn(async (path: string) => ok(path.startsWith('/api/feed/places?') ? [other, place] : []))
  const view = mount(request)
  await view.render()
  await act(async () => { await new Promise(resolve => setTimeout(resolve, 0)) })
  const url = request.mock.calls.find(([path]) => path.startsWith('/api/feed/places?'))?.[0]
  const params = new URL(url!, 'https://example.invalid').searchParams
  expect(params.get('sort')).toBe('discover')
  expect(params.get('limit')).toBe('3')
  expect(params.get('rotation')).toMatch(/^\d+$/)
  expect(view.host.querySelector('main a')?.getAttribute('href')).toContain('place=unknown')
  expect(view.host.querySelector('main img')?.getAttribute('src')).toBe('/places/Q190128.jpg')
  expect(view.host.querySelector('a[href*="place=unknown"] img')).toBeNull()
  expect(view.host.textContent).not.toContain('Phú Quốc')
  await act(async () => { await import('./PlaceDiscovery') })
  await act(async () => view.button('Địa điểm')?.click())
  await act(async () => { await new Promise(resolve => setTimeout(resolve, 0)) })
  await act(async () => view.button('Đã lưu')?.click())
  expect(view.route()).toContain('bookmarks=1')
  expect(view.host.querySelectorAll('article')).toHaveLength(1)
  await act(async () => view.host.querySelector<HTMLAnchorElement>('#place-wd-Q190128')?.click())
  expect(view.host.querySelector('header h2')?.textContent).toBe(place.name)
  await act(async () => view.host.querySelector<HTMLAnchorElement>('main a')?.click())
  expect(view.route()).toContain('bookmarks=1')
  await act(async () => view.button('Xóa bộ lọc')?.click())
  expect(view.host.querySelectorAll('article')).toHaveLength(2)
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
})

it('uses public covers only on matching places and falls back without substituting another image', async () => {
  const place = {id:'vn-01', name:'Hà Nội', kind:'province', latitude:21, longitude:105, saved:false}
  const rows = [
    {...place, coverUrl:'https://media.example.invalid/hanoi.jpg'},
    {...place, id:'vn-02', coverUrl:'data:text/html,invalid'},
    {...place, id:'wd-Q25281', coverUrl:'https://media.example.invalid/other.jpg'},
  ]
  const view = mount(vi.fn(async (path:string) => ok(path.startsWith('/api/feed/places?') ? rows : [])))
  await view.render()
  await act(async () => { await new Promise(resolve => setTimeout(resolve, 0)) })
  const photos = () => [...view.host.querySelectorAll('main img')].map(img => img.getAttribute('src'))
  expect(photos()).toEqual([rows[0].coverUrl, '/places/Q25281.jpg'])
  await act(async () => { view.host.querySelector('main img')!.dispatchEvent(new Event('error')) })
  expect(photos()).toEqual(['/places/Q25281.jpg'])
  await act(async () => { view.host.querySelector('main img')!.dispatchEvent(new Event('error')) })
  expect(photos()).toEqual([rows[2].coverUrl])
  await act(async () => { view.host.querySelector('main img')!.dispatchEvent(new Event('error')) })
  expect(photos()).toEqual([])
})
it('browses global posts without GPS and preserves pagination while previewing and closing',async()=>{
  const request=vi.fn(async(path:string)=>{
    const item={id:8,author:'mai',content:'Sapa',visibility:'public'}
    return Response.json(path.includes('before=8') ? {items:[{...item,id:7,content:'Da Nang'}],nextCursor:null}
      : {items:[item,{...item,id:9,visibility:'private',content:'Hidden'}],nextCursor:8})
  })
  const view=mount(request,'/discover?tab=posts','en')
  await view.render()
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  expect(view.host.textContent).not.toContain('Hidden')
  await act(async()=>view.button('Load more posts')!.click())
  expect(view.host.querySelectorAll('article')).toHaveLength(2)
  await act(async()=>view.host.querySelector<HTMLButtonElement>('article button')!.click())
  const dialog=document.querySelector('[role=dialog]')!
  expect(dialog.textContent).toContain('Sapa')
  await act(async()=>dialog.querySelector<HTMLButtonElement>('[aria-label="Next post"]')!.click())
  expect(dialog.textContent).toContain('Da Nang')
  await act(async()=>dialog.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true})))
  expect(document.querySelector('[role=dialog]')).toBeNull()
  expect(view.host.querySelectorAll('article')).toHaveLength(2)
  expect(request).toHaveBeenCalledTimes(2)
})
it('finds opt-in companions, reuses friend actions and never starts a location scan',async()=>{
  const user={id:9,username:'mai',displayName:'Mai'}
  const request=vi.fn(async(_path:string)=>Response.json({items:[{...user,destination:'Hội An',startDate:'2026-07-01',endDate:'2026-07-02'}],nextCursor:null}))
  const view=mount(request,'/discover?tab=companions')
  await view.render()
  expect(request.mock.calls[0][0]).toBe('/api/feed/travel/companions?q=')
  expect(view.host.querySelector('article')?.textContent).toContain('Hội An')
  await act(async()=>view.host.querySelector<HTMLButtonElement>('article button')!.click())
  expect(view.props.actOnFriend).toHaveBeenCalledWith({...user,online:false})
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  for(const locale of ['en','vi','zh','ja','ko']){
    await view.setLocale(locale)
    expect(view.host.querySelector('#companion-heading')?.textContent).not.toMatch(/discover\./)
  }
  expect(request).toHaveBeenCalledTimes(1)
})
it('loads the next suggested community page and filters the combined results by topic',async()=>{
  const request=vi.fn(async(path:string)=>ok(path.includes('before=2')?[{id:1,name:'Hoi An',topic:'Travel',visibility:'public'}]
    :Array.from({length:30},(_,i)=>({id:31-i,name:'Art '+i,topic:'Art',visibility:'public'}))))
  const view=mount(request,'/discover?tab=communities','en')
  await view.render()
  expect(request.mock.calls[0][0]).toContain('suggested=1')
  await act(async()=>view.host.querySelector<HTMLButtonElement>('.explore-communities > button')!.click())
  expect(view.host.querySelectorAll('article')).toHaveLength(31)
  await act(async()=>view.button('Travel')!.click())
  expect(view.host.querySelectorAll('article')).toHaveLength(1)
  expect(view.host.textContent).toContain('Hoi An')
})
it('keeps topic filters on return and keeps the preview independent',async()=>{
  const topic={key:'food',name:'Food trip',postCount:2,authorCount:1}
  const request=vi.fn(async(path:string)=>{
    if(path.startsWith('/api/feed/topics?limit=')) return Response.json({items:[topic],hasMore:false})
    return ok([])
  })
  const view=mount(request,'/discover?tab=topics','en')
  await view.render()
  await act(async()=>view.button('Food')!.click())
  await act(async()=>view.host.querySelector<HTMLButtonElement>('.explore-community-card')!.click())
  expect(view.route()).toContain('topic=food')
  await act(async()=>view.host.querySelector<HTMLButtonElement>('.explore-section-heading button:last-child')!.click())
  expect(view.button('Food')?.getAttribute('aria-pressed')).toBe('true')
  expect(request.mock.calls.at(-1)?.[0]).toContain('category=food')
  await act(async()=>view.host.querySelector<HTMLButtonElement>('[data-tab=all]')!.click())
  const preview = request.mock.calls.filter(([path])=>path.includes('/feed/topics?limit=')).at(-1)?.[0]
  expect(preview).toContain('limit=4&')
  expect(preview).not.toContain('category=food')
})

it('retains nearby results if refreshing GPS fails and does not request worldwide posts again',async()=>{
  const request=vi.fn(async(path:string)=>Response.json(path.includes('/nearby')?
    {posts:[{id:2,author:'linh',content:'Near here',visibility:'public',distanceMeters:400}],nextCursor:null}:{items:[],nextCursor:null}))
  const view=mount(request,'/discover?tab=posts','en')
  await view.render()
  await act(async()=>view.button('Find posts near me')!.click())
  vi.mocked(getCurrentPositionSmart).mockRejectedValueOnce(Error('denied'))
  await act(async()=>view.button('Update location')!.click())
  expect(view.host.textContent).toContain('Near here')
  expect(view.host.querySelector('[role=alert]')).not.toBeNull()
  expect(request.mock.calls.filter(([path])=>path.includes('/discover/posts'))).toHaveLength(1)
})

it('keeps the Discover menu usable by keyboard while posts are loading', async () => {
  let complete!: (response: Response) => void
  const pending = new Promise<Response>(resolve => { complete = resolve })
  const view = mount(() => pending, '/discover?tab=posts', 'en')
  await view.render()
  expect(view.host.querySelector('[data-slot="skeleton"]')).not.toBeNull()
  const first = view.host.querySelector<HTMLButtonElement>('[data-tab="all"]')!
  const menu = view.host.querySelector<HTMLButtonElement>('nav button[aria-expanded]')!
  first.focus()
  first.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowRight', bubbles: true }))
  expect(document.activeElement).toBe(view.host.querySelector('[data-tab="places"]'))
  await act(async () => menu.click())
  expect(menu.getAttribute('aria-expanded')).toBe('true')
  await act(async () => { first.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })) })
  expect(menu.getAttribute('aria-expanded')).toBe('false')
  expect(document.activeElement).toBe(menu)
  await act(async () => complete(Response.json({ items: [], nextCursor: null })))
  expect(view.host.querySelector('[data-slot="skeleton"]')).toBeNull()
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
})
it('restricts the preview and can select a community topic beyond the first page', async () => {
  const groups=Array.from({length:30},(_,i)=>({id:i+2,name:'Art '+i,topic:'Art',visibility:'public'}))
  const request=vi.fn(async(path:string)=>{
    if (!path.startsWith('/api/groups/public')) return ok([])
    const items=path.includes('topic=Travel')?[{id:1,name:'Da Lat',topic:'Travel',visibility:'public'}]:groups
    return Response.json({items,topics:['Art','Travel']})
  })
  const view=mount(request,'/discover','en')
  await view.render()
  expect(view.host.querySelectorAll('.explore-communities article')).toHaveLength(4)
  await act(async()=>view.host.querySelector<HTMLButtonElement>('[data-tab=communities]')!.click())
  expect(view.host.querySelectorAll('.explore-communities article')).toHaveLength(30)
  await act(async()=>view.button('Travel')!.click())
  expect(view.host.querySelector('.explore-communities')?.textContent).toContain('Da Lat')
  expect(view.host.querySelectorAll('.explore-communities article')).toHaveLength(1)
})

it('uses the server query for nearby results and renders matching place and topic metadata', async()=>{
  const request=vi.fn(async(path:string,init?:RequestInit)=>{
    if(!path.includes('/nearby'))return Response.json({items:[],nextCursor:null})
    const {q}=JSON.parse(String(init?.body))
    const post={id:8,author:'linh',content:'Weekend',visibility:'public',distanceMeters:60,
      place:{id:'wd-Q25281',name:'Đà Lạt'}, topics:['Travel'],createdAt:'2026-01-01T00:00:00Z'}
    return Response.json({posts:q==='da lat'?[post]:[],nextCursor:null})
  })
  const view=mount(request,'/discover?tab=posts','en')
  view.props.scopedHeaderSearch=true
  view.props.globalSearch='da lat'
  await view.render()
  await act(async()=>view.button('Find posts near me')!.click())
  await act(async()=>{await new Promise(resolve=>setTimeout(resolve,300))})
  expect(view.host.textContent).toContain('Weekend')
  await act(async()=>view.button('Quick view')!.click())
  const dialog=document.querySelector('[role=dialog]')!
  expect(dialog.textContent).toContain('Đà Lạt')
  expect(dialog.textContent).toContain('#Travel')
  expect(dialog.querySelector('time')).toBeTruthy()
})

it('translates a failed people request when the locale changes',async()=>{
  const view=mount(async()=>Response.json({}, {status:503}),'/discover?tab=people','en')
  await view.render()
  const alert=()=>view.host.querySelector('[role=alert]')?.textContent
  expect(alert()).toContain('Could not load suggested people')
  await view.setLocale('vi')
  expect(alert()).toContain('Không tải được gợi ý kết nối')
})


it('opens destinations without asking for location and keeps nearby scanning explicit', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  await act(async () => view.button('Tìm điểm đến')?.click())
  expect(view.route()).toBe('/discover?tab=places')
  expect(view.props.findNearby).not.toHaveBeenCalled()
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
})

it('loads public travel stories without geolocation and paginates older ones', async () => {
  const story = (id: number) => ({
    id, author: 'an', authorDisplayName: 'An', content: 'Chuyến đi ' + id, visibility: 'public',
    createdAt: '2026-01-01T00:00:00Z', likes: 3, commentCount: 2, topics: ['Đà Nẵng'],
  })
  const request = vi.fn(async (path: string) => path.startsWith('/api/feed/discover/posts?')
    ? Response.json(path.includes('before=') ? {items: [story(1)], nextCursor: null} : {items: [story(10), story(2)], nextCursor: 2})
    : ok([]))
  const view = mount(request, '/discover?tab=posts')
  await view.render()
  expect(String(request.mock.calls[0]?.[0])).toContain('/api/feed/discover/posts?')
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
  expect(view.host.textContent).toContain('Chuyến đi 10')
  expect(view.host.querySelector('a[href="/an/post/10"]')).not.toBeNull()
  await act(async () => view.button('Tải thêm bài viết')?.click())
  expect(view.host.querySelector('a[href="/an/post/1"]')).not.toBeNull()
  expect(String(request.mock.calls.at(-1)?.[0])).toContain('before=2')
})

it('brings the active category into view without losing its position on a language switch', async () => {
  const view = mount(vi.fn(async () => ok([])))
  await view.render()
  const main = view.host.querySelector('main')!
  main.scrollTop = 350
  await act(async () => view.button('Mọi người')?.click())
  expect(main.scrollTop).toBe(0)
  expect(main.querySelector('header h2')?.textContent).toBe('Gặp những người bạn mới')
  main.scrollTop = 140
  await view.setLocale('en')
  expect(main.scrollTop).toBe(140)
  expect(main.querySelector('header h2')?.textContent).toBe('Meet new people')
  expect(view.props.findNearby).not.toHaveBeenCalled()
})

it('keeps the community tab active for group links and paginates public groups', async () => {
  const group = (id: number) => ({ id, name: 'Board ' + id, memberCount: 2, visibility: 'public' })
  const request = vi.fn(async (path: string) => ok(path.includes('before=2') ? [group(1)] :
    Array.from({ length: 30 }, (_, index) => group(31 - index))))
  const view = mount(request, '/discover?tab=communities')
  await view.render()
  await act(async () => view.button('Tải thêm')?.click())
  expect(view.host.querySelectorAll('.explore-community-card')).toHaveLength(31)
  const link = view.host.querySelectorAll<HTMLAnchorElement>('.explore-community-copy h3 a')[30]
  expect(link.getAttribute('href')).toBe('/discover?tab=communities&community=1')
  await act(async () => { link.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 })) })
  expect(view.route()).toBe('/discover?tab=communities&community=1')
  await act(async () => view.button('Mọi người')?.click())
  expect(view.route()).toBe('/discover?tab=people')
})

it('opens travel questions filtered by destination and topic without requesting GPS', async () => {
  await import('./TravelCommunity')
  const request = vi.fn(async (path: string) => path.includes('/community/entries')
    ? Response.json({ items: [], hasMore: false }) : ok([]))
  const view = mount(request, '/discover?tab=travel&place=vn-01&topic=trekking', 'en')
  await view.render()
  await vi.waitFor(() => {
    const path = request.mock.calls.find(([url]) => url.includes('/community/entries'))?.[0]
    expect(path).toContain('kind=question')
    expect(path).toContain('place=vn-01')
    expect(path).toContain('topic=trekking')
  })
  for (const locale of ['vi', 'zh', 'ko', 'ja', 'en']) {
    await view.setLocale(locale)
    expect(view.host.textContent).not.toContain('discover.hub')
  }
  expect(getCurrentPositionSmart).not.toHaveBeenCalled()
})
