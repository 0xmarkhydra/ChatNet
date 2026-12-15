import { chromium } from 'playwright'
import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { mkdirSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

process.chdir(fileURLToPath(new URL('..', import.meta.url)))
import { setTimeout as delay } from 'node:timers/promises'

// Reserve a fresh port for each run. Reusing 5173 could silently test a stale Vite process.
const port = await new Promise((resolvePort, reject) => {
  const probe = createServer()
  probe.once('error', reject)
  probe.listen(0, '127.0.0.1', () => {
    const value = probe.address().port
    probe.close(() => resolvePort(value))
  })
})
const origin = 'http://127.0.0.1:' + port
mkdirSync('output/playwright/layout', { recursive: true })
const server = spawn(process.execPath, [resolve('node_modules/vite/bin/vite.js'), '--host', '127.0.0.1', '--port', String(port), '--strictPort'], { stdio: ['ignore', 'pipe', 'pipe'] })
let logs = ''
let serverStarted = false
server.stdout.on('data', chunk => { logs += chunk.toString(); if (logs.includes('ready in') && logs.includes('http://127.0.0.1')) serverStarted = true })
server.stderr.on('data', chunk => { logs += chunk.toString() })
let browser
const check = (value, message) => { if (!value) throw new Error(message) }

const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43), sessionId: 'profile-test',
  user: { id: 1, username: 'tester', displayName: 'Người dùng kiểm thử với tên tiếng Việt dài', email: 'test@example.invalid' },
}
let posts = Array.from({ length: 17 }, (_, i) => ({
  id: 17 - i, author: 'tester', content: 'Khoảnh khắc ' + (17 - i),
  visibility: i % 2 ? 'private' : 'friends', likes: 0, liked: false, comments: [],
  createdAt: new Date().toISOString(),
}))
let failList = false
let failCreate = false
let privacy = { searchableByUsername: true, searchableByName: true, searchableByEmail: false, allowFriendRequests: true, showOnlineStatus: true }
let privacyWrites = 0
const errors = []
const mapFixture = JSON.parse(readFileSync(new URL('../src/features/profile/assets/travel-boundaries.json', import.meta.url)))
const avatarOnly = process.argv.includes('--avatar-navigation')
const visitorOnly = process.argv.includes('--visitor')
const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'Authorization, Content-Type', 'access-control-allow-methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS' }
try {
  for (let i = 0; i < 60; i++) {
    if (server.exitCode !== null) throw new Error('Vite exited: ' + logs)
    try { if (serverStarted && (await fetch(origin)).ok) break } catch {}
    await delay(200)
  }
  try {
    browser = await chromium.launch({ headless: true })
  } catch (error) {
    if (!String(error).includes("Executable doesn't exist")) throw error
    browser = await chromium.launch({ headless: true, channel: 'chrome' })
  }
  for (const width of avatarOnly ? [320, 390] : [320, 390, 768, 1024, 1440]) {
    console.log('Checking viewport ' + width)
    const context = await browser.newContext({ viewport: { width, height: 844 }, reducedMotion: 'reduce', serviceWorkers: 'block' })
    await context.addInitScript(value => localStorage.setItem('chatnet-session', JSON.stringify(value)), session)
    let passportVisibility = 'details'
    let managedTrips = []
    let failTripOnce = false
    const tripWrites = []
    const page = await context.newPage()
    page.on('pageerror', error => errors.push(error.message))
    await context.route('http://localhost:8080/**', route => {
      const req = route.request()
      const u = new URL(req.url())
      const json = (data, status = 200) => route.fulfill({ status, headers: cors, contentType: 'application/json', body: JSON.stringify(data) })
      if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors })
      if (u.pathname === '/api/events') return route.fulfill({ headers: cors, contentType: 'text/event-stream', body: ': connected\n\n' })
      if (u.pathname === '/api/feed/travel/catalog') return json({ version: mapFixture.catalogVersion, countryCode: 'VN', provincesTotal: mapFixture.vietnam.length, provinces: mapFixture.vietnam.map(({code}) => ({code, name: code === '01' ? 'Hà Nội' : code})) })
      if (u.pathname === '/api/feed/travel/me/settings' && req.method() === 'PUT') {
        passportVisibility = req.postDataJSON().visibility
        return json({ visibility: passportVisibility })
      }
      if (u.pathname.startsWith('/api/feed/travel/me/trips/')) {
        const id = u.pathname.split('/').at(-1)
        if (req.method() === 'DELETE') {
          managedTrips = managedTrips.filter(item => item.id !== id)
          return route.fulfill({ status: 204, headers: cors })
        }
        if (req.method() === 'PUT') {
          const value = req.postDataJSON()
          tripWrites.push(id)
          managedTrips = [...managedTrips.filter(item => item.id !== id), value]
          if (failTripOnce) { failTripOnce = false; return json({ error: 'lost confirmation' }, 503) }
          return json(value)
        }
      }
      if (u.pathname.endsWith('/trips') && u.pathname.startsWith('/api/feed/travel/passports/')) return json({ trips: managedTrips, nextCursor: null })
      if (u.pathname.startsWith('/api/feed/travel/passports/')) {
        const isOwner = u.pathname.endsWith('/tester')
        return json({ isOwner, visibility: isOwner ? passportVisibility : 'details', geographyStatus: 'ready', geographyVersion: mapFixture.version, catalogVersion: mapFixture.catalogVersion,
          provincesVisited: 1, provincesTotal: mapFixture.vietnam.length, countriesCount: 1, tripsCount: 1, tripsThisMonth: 1,
          provinces: [{ code: '01', firstVisitedAt: '2026-12-01T00:00:00Z' }], countries: [{ code: 'VN', firstVisitedAt: '2026-12-01T00:00:00Z' }],
          trips: [{ id: 'test-trip', title: 'Chuyến đi kiểm thử', destination: 'Hà Nội', startDate: '2026-12-10', endDate: '2026-12-12', shared: true, current: true, lookingForCompanion: false }],
          currentTrip: null, badges: ['first_checkin'] })
      }
      if (u.pathname === '/api/friends') return json(Array.from({ length: 5 }, (_, i) => ({ id: i + 2, username: 'friend' + i, displayName: 'Bạn ' + i, online: false, status: 'accepted', updatedAt: new Date().toISOString() })))
      if (u.pathname === '/api/users/friend0/profile') return json({ id: 2, username: 'friend0', displayName: 'Bạn kiểm thử', allowFriendRequests: true, avatarSet: false, coverSet: false, bio: 'Tiểu sử công khai', city: 'Hà Nội', updatedAt: new Date().toISOString() })
      if (u.pathname === '/api/users/friend0/note') return json({ note: null })
      if (u.pathname === '/api/posts' && u.searchParams.get('author') === 'friend0') return json([{ ...posts[0], id: 201, author: 'friend0', visibility: 'public', content: 'Bài viết công khai' }])
      if (u.pathname === '/api/profile') return json({ ...session.user, avatarSet: false, coverSet: false, bio: 'Cà phê sáng', updatedAt: new Date().toISOString() })
      if (u.pathname === '/api/profile/note') return json({ note: { content: 'N'.repeat(60), visibility: 'friends', version: '1', createdAt: new Date().toISOString(), expiresAt: new Date(Date.now() + 86400000).toISOString() } })
      if (u.pathname === '/api/stories/highlights') return json([{ id: 52, author: 'tester', title: 'Du lịch', text: 'Một ngày đẹp', background: 'indigo', createdAt: new Date().toISOString(), expiresAt: new Date(Date.now() + 86400000).toISOString() }])
      if (u.pathname === '/api/preferences' || u.pathname === '/api/preferences/translation') return json({ appLocale: 'vi', autoTranslate: false, targetLanguage: 'vi' })
      if (u.pathname === '/api/privacy') {
        if (req.method() === 'PUT') {
          privacy = req.postDataJSON()
          privacyWrites += 1
        }
        return json(privacy)
      }
      if (u.pathname === '/api/push/config') return json({ configured: false })
      if (u.pathname === '/api/posts' && req.method() === 'POST') {
        if (failCreate) return json({ error: 'Không đăng được bài viết' }, 500)
        const post = { ...posts[0], ...req.postDataJSON(), id: 100, comments: [], likes: 0 }
        posts = [post, ...posts.filter(item => item.id !== post.id)]
        return json(post, 201)
      }
      if (u.pathname === '/api/posts') {
        if (u.searchParams.get('scope') !== 'mine') return json([])
        if (failList) return json({ error: 'offline' }, 503)
        const before = Number(u.searchParams.get('before') || 0)
        return json(posts.filter(item => !before || item.id < before).slice(0, Number(u.searchParams.get('limit') || 15)))
      }
      if ((u.pathname.endsWith('/like') || u.pathname.endsWith('/reactions'))) {
        const post = posts.find(item => item.id === Number(u.pathname.split('/')[3]))
        post.liked = !post.liked
        post.likes = post.liked ? 1 : 0
        post.myReaction = post.liked ? (req.postDataJSON()?.emoji || '👍') : ''
        return json(post)
      }
      return json([])
    })
    if (visitorOnly) {
      await page.goto(origin + '/users/friend0')
      const visitor = page.getByRole('region', { name: 'Trang cá nhân người dùng' })
      await visitor.getByRole('heading', { name: 'Bạn kiểm thử' }).waitFor()
      await visitor.locator('article[data-post-id]').first().waitFor()
      check(await visitor.getByRole('heading', { name: 'Bản đồ dấu chân' }).count() === 0, 'Posts must remain the default tab')
      const originalHero = visitor.locator(width <= 760 ? '.profile-mobile-full-hero' : '.profile-page-hero')
      const originalHeroHeight = (await originalHero.boundingBox())?.height
      await visitor.getByRole(width <= 760 ? 'button' : 'tab', { name: 'Hành trình', exact: true }).click()
      await visitor.getByRole('heading', { name: 'Bản đồ dấu chân' }).waitFor()
      check(Math.abs((await originalHero.boundingBox())?.height - originalHeroHeight) <= 1, 'Travel changed profile header height')
      await visitor.locator('svg [data-geography-code="01"][data-visited="true"]').waitFor({state:'attached'})
      check(await visitor.locator('svg [data-geography-code][data-visited="true"]').count() === 1, 'Only the recorded province should be highlighted')
      await visitor.getByRole('button', { name: 'Thế giới', exact: true }).click()
      await visitor.locator('svg [data-geography-code="VN"][data-visited="true"]').waitFor({state:'attached'})
      check(await visitor.locator('svg [data-geography-code]').count() === mapFixture.world.length, 'World geometry incomplete')
      await visitor.getByRole('group', { name: 'Bản đồ dấu chân' }).getByRole('button', { name: 'Việt Nam', exact: true }).click()
      await visitor.getByRole('group', { name: 'Đã ghi nhận' }).getByRole('button', { name: 'Hà Nội', exact: true }).click()
      await visitor.getByRole('status').filter({ hasText: 'Ghi nhận lần đầu' }).waitFor()
      await visitor.locator('#visitor-profile-tab-content').getByRole('listitem').filter({ hasText: /^Hà Nội$/ }).waitFor()
      await visitor.getByRole(width <= 760 ? 'button' : 'tab', { name: 'Địa điểm', exact: true }).click()
      await visitor.locator('#visitor-profile-tab-content').getByRole('listitem').filter({ hasText: /^Hà Nội$/ }).waitFor()
      await visitor.getByRole(width <= 760 ? 'button' : 'tab', { name: 'Hành trình', exact: true }).click()
      check(await visitor.locator('.visitor-scroll').evaluate(node => node.scrollWidth <= node.clientWidth + 1), 'Travel passport horizontal overflow')
      await page.screenshot({ path: 'output/playwright/layout/visitor-travel-passport-' + width + '.png' })
      await visitor.getByRole(width <= 760 ? 'button' : 'tab', { name: 'Bài viết', exact: true }).click()
      await visitor.locator('article[data-post-id]').first().waitFor()
      check(await visitor.getByRole('button', { name: 'Nhắn tin' }).isVisible(), 'Visitor message missing')
      check(await visitor.locator('header.visitor-toolbar').count() === 0, 'Visitor header must be removed')
      check(await page.locator('.chatnet-appbar').count() === 0, 'Shared header must be omitted on visitor')
      check(await visitor.evaluate(node => !!node.closest('[data-route-page="profile"]')), 'Visitor must be in route outlet')
      check(await visitor.getByRole('button', { name: 'Chỉnh sửa hồ sơ' }).count() === 0, 'Visitor has owner control')
      if (width <= 760) {
        const cover = await visitor.locator('.profile-mobile-full-hero .has-account-cover').boundingBox()
        const avatar = await visitor.locator('[data-profile-avatar-wrap]').boundingBox()
        check(cover && cover.width === width && cover.height === 250 && avatar?.width === 180, 'Visitor cover/avatar dimensions: ' + JSON.stringify({cover,avatar}))
        const feed = await visitor.locator('.feed.zalo-feed').boundingBox()
        check(feed && Math.abs(feed.width-width)<=1, 'Visitor feed width: '+JSON.stringify(feed))
        check(await visitor.getByRole('heading',{name:'Xem nhanh'}).isVisible(), 'Visitor quick details missing')
        await visitor.getByRole('button',{name:'Ảnh',exact:true}).click()
        await visitor.getByText('Chưa có ảnh được chia sẻ với bạn.', { exact: true }).waitFor()
        await visitor.getByRole('button',{name:'Bài viết',exact:true}).click()
        await visitor.getByText('Bài viết công khai').waitFor()
        check(await visitor.locator('.visitor-scroll').evaluate(node => node.scrollWidth <= node.clientWidth + 1), 'Visitor horizontal overflow')
      } else check(await visitor.locator('.profile-mobile-full-hero').count() === 0, 'Desktop visitor changed')
      await page.screenshot({path:'output/playwright/layout/visitor-profile-'+width+'.png'})
      if (width <= 760) {
        // Map interaction scrolls the page down; restore the scroll-reactive mobile nav
        // through the same upward scroll a user performs before navigating.
        await visitor.locator('.visitor-scroll').evaluate(node => node.scrollTo({ top: 0, behavior: 'instant' }))
        await page.mouse.move(width / 2, 400)
        await page.mouse.wheel(0, -1200)
        await page.getByRole('navigation',{name:'Điều hướng chính'}).getByRole('button',{name:'Cá nhân'}).click()
      }
      else { const sidebar = page.locator('.app-sidebar'); check(await sidebar.isVisible(), 'Desktop sidebar missing'); await sidebar.locator('.app-sidebar-account').click() }
      await visitor.waitFor({state:'detached'})
      await context.close()
      continue
    }
    await page.goto(origin)
    if (width > 760) {
      await page.locator('.app-sidebar-account').click()
      await page.getByRole('button', { name: 'Chỉnh sửa trang cá nhân' }).waitFor()
      check(await page.locator('.profile-mobile-full-hero').count() === 0, 'Desktop must not use mobile hero')
      await page.locator('article[data-post-id]').nth(14).waitFor()
      check(await page.getByRole('heading', { name: 'Bản đồ dấu chân' }).count() === 0, 'Desktop posts must be default')
      await page.getByRole('tab', { name: 'Hành trình', exact: true }).click()
      await page.getByRole('img', { name: 'Bản đồ dấu chân' }).waitFor()
      await page.getByRole('button', { name: 'Quản lý hộ chiếu du lịch' }).waitFor()
      await page.getByRole('heading', { name: 'Chuyến đi nổi bật' }).waitFor()
      await page.getByRole('tab', { name: 'Bài viết', exact: true }).click()
      await page.locator('article[data-post-id]').nth(14).waitFor()
      check(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Desktop horizontal overflow at ' + width)
      await context.close()
      continue
    }
    await page.getByRole('navigation', { name: 'Điều hướng chính' }).getByRole('button', { name: 'Cá nhân' }).click()
    await page.locator('.profile-mobile-full-hero h1').waitFor()
    await page.getByRole('button', { name: 'Cài đặt', exact: true }).click()
    async function checkMobileProfileColors() {
      const colors = await page.evaluate(() => {
        const avatar = document.querySelector('.profile-view > :is(.profile-page-hero, .profile-mobile-full-hero) .profile-hero-avatar')
        const account = document.querySelector('.app-sidebar-avatar')
        const cover = document.querySelector('.profile-view > :is(.profile-page-hero, .profile-mobile-full-hero) .has-account-cover')
        if (!avatar || !account || !cover) return null
        const read = node => getComputedStyle(node).getPropertyValue('--soco-avatar-gradient').trim()
        return { cover: read(cover), account: read(account), avatar: getComputedStyle(avatar).backgroundImage,
          accountAvatar: getComputedStyle(account).backgroundImage, overflow: document.documentElement.scrollWidth > innerWidth + 1 }
      })
      check(colors?.account && colors.cover === colors.account, 'Mobile fallback cover must share the account palette')
      check(colors.avatar === colors.accountAvatar && !colors.overflow, 'Mobile avatar color or profile width differs from the account layout')
    }
    if (width === 390) {
      const avatar = page.getByRole('button', { name: 'Tùy chọn ảnh đại diện' })
      const profileLink = page.getByRole('button', { name: 'Mở trang cá nhân' })
      await profileLink.waitFor()
      await checkMobileProfileColors()
      const hero = page.locator('.profile-view > .profile-page-hero-compact')
      const bounds = await hero.boundingBox()
      check(bounds && bounds.height <= 196, 'Mobile overview card is too tall')
      const touch = await profileLink.boundingBox()
      check(touch && touch.height >= 44, 'Mobile profile action must keep a 44 px touch target')
      await avatar.click()
      await page.getByRole('menuitem', { name: 'Xem ảnh đại diện' }).click()
      const preview = page.getByRole('dialog', { name: 'Ảnh đại diện', exact: true })
      await preview.waitFor()
      await preview.getByRole('button', { name: 'Thêm ảnh đại diện' }).click()
      await preview.waitFor({ state: 'hidden' })
      const picker = page.getByRole('dialog', { name: 'Đổi ảnh đại diện' })
      await picker.waitFor()
      await page.keyboard.press('Escape')
      await picker.waitFor({ state: 'hidden' })
      await page.waitForFunction(() => document.activeElement?.getAttribute('aria-label') === 'Tùy chọn ảnh đại diện')
      check(await profileLink.isVisible(), 'Avatar preview changed the profile screen')
      await avatar.click()
      await page.getByRole('menuitem', { name: 'Đổi ảnh đại diện' }).click()
      await picker.waitFor()
      await page.keyboard.press('Escape')
      await picker.waitFor({ state: 'hidden' })
      check(await profileLink.isVisible(), 'Avatar picker changed the profile screen')
    }
    await page.getByRole('button', { name: 'Mở trang cá nhân' }).click()
    await page.locator('.profile-mobile-full-hero h1').waitFor()
    if (width <= 390) {
      await checkMobileProfileColors()
      check(await page.getByRole('heading', { name: 'Bản đồ dấu chân' }).count() === 0, 'Mobile posts must be default')
      await page.getByRole('group', { name: 'Nội dung trang cá nhân' }).getByRole('button', { name: 'Hành trình', exact: true }).click()
      await page.getByRole('heading', { name: 'Bản đồ dấu chân' }).waitFor()
      await page.getByRole('img', { name: 'Bản đồ dấu chân' }).waitFor()
      if (width === 390) {
        await page.getByRole('button', { name: 'Quản lý hộ chiếu du lịch' }).click()
        const manager = page.getByRole('dialog', { name: 'Quản lý hộ chiếu du lịch' })
        await manager.getByRole('button', { name: 'Thêm chuyến đi' }).click()
        await manager.getByLabel('Tên chuyến đi', { exact: true }).fill('Chuyến đi mới')
        await manager.getByLabel('Điểm đến', { exact: true }).fill('Đà Nẵng')
        await manager.getByLabel('Ngày bắt đầu').fill('2026-12-10')
        await manager.getByLabel('Ngày kết thúc').fill('2026-12-12')
        check(!await manager.getByRole('checkbox', { name: 'Tìm bạn đồng hành' }).isEnabled(), 'Companion flag requires current trip')
        failTripOnce = true
        await manager.getByRole('button', { name: 'Lưu', exact: true }).click()
        await manager.getByRole('alert').getByText('Không thể xác nhận thay đổi. Hãy thử lại.').waitFor()
        check(await manager.getByLabel('Tên chuyến đi', { exact: true }).inputValue() === 'Chuyến đi mới', 'Failed write lost trip draft')
        await manager.getByRole('button', { name: 'Lưu', exact: true }).click()
        await manager.getByRole('listitem').filter({ hasText: 'Chuyến đi mới' }).waitFor()
        check(tripWrites.length === 2 && tripWrites[0] === tripWrites[1] && managedTrips.length === 1, 'Retry must reuse UUID')
        await manager.getByLabel('Quyền hiển thị hộ chiếu').selectOption('private')
        const visibilityResponse = page.waitForResponse(response => response.url().endsWith('/api/feed/travel/me/settings') && response.request().method() === 'PUT')
        await manager.getByRole('button', { name: 'Lưu thay đổi', exact: true }).click()
        check((await visibilityResponse).ok(), 'Passport settings write failed')
        await manager.getByRole('button', { name: 'Xóa chuyến đi', exact: true }).waitFor()
        check(passportVisibility === 'private', 'Passport settings not persisted')
        await manager.getByRole('button', { name: 'Sửa', exact: true }).click()
        await manager.getByLabel('Tên chuyến đi', { exact: true }).fill('Chuyến đi đã sửa')
        await manager.getByRole('button', { name: 'Lưu', exact: true }).click()
        await manager.getByRole('listitem').filter({ hasText: 'Chuyến đi đã sửa' }).waitFor()
        check(managedTrips.length === 1 && tripWrites[2] === tripWrites[0], 'Edit must preserve existing UUID')
        await manager.getByRole('button', { name: 'Xóa chuyến đi', exact: true }).click()
        await manager.getByRole('button', { name: 'Xác nhận', exact: true }).click()
        await manager.getByText('Chưa có chuyến đi nào.', { exact: true }).waitFor()
        check(managedTrips.length === 0, 'Trip deletion not persisted')
        await page.keyboard.press('Escape')
        await manager.waitFor({ state: 'hidden' })
      }
      await page.getByRole('group', { name: 'Nội dung trang cá nhân' }).getByRole('button', { name: 'Bài viết', exact: true }).click()
      const hero = page.locator('.profile-mobile-full-hero')
      await hero.waitFor()
      check(await hero.getByRole('button', { name: 'Quay lại hồ sơ' }).count() === 0, 'Cover toolbar must be removed')
      const style = await hero.getByRole('button', { name: 'Tạo tin' }).evaluate(node => { const c = getComputedStyle(node); return { color: c.color, weight: c.fontWeight, size: c.fontSize } })
      check(style.color === 'rgb(255, 255, 255)' && style.weight === '700' && style.size === '14px', 'Story button typography and contrast: ' + JSON.stringify(style))
      const cover = await hero.locator('.has-account-cover').boundingBox()
      const avatar = await hero.locator('[data-profile-avatar-wrap]').boundingBox()
      check(cover && avatar && Math.abs((cover.x + cover.width / 2) - (avatar.x + avatar.width / 2)) <= 1
        && avatar.y < cover.y + cover.height && avatar.y + avatar.height > cover.y + cover.height, 'Timeline avatar must center across the cover edge')
      check(await hero.getByRole('button', { name: 'Tạo tin' }).isVisible(), 'Mobile Story action missing')
      check(await hero.getByRole('button', { name: 'Chỉnh sửa hồ sơ', exact: true }).isVisible(), 'Editor action missing beside Story')
      check(avatar && avatar.width === 180 && cover && cover.height === 250, 'Mobile hero dimensions must match brief')
      check(cover.width === width, 'Cover should span the viewport')
      const note = hero.getByRole('button', { name: 'Xem ghi chú' })
      await note.waitFor()
      const noteBox = await note.boundingBox()
      check(noteBox && noteBox.y + noteBox.height <= avatar.y, 'Long note overlaps the avatar')
      check(noteBox.x >= 0 && noteBox.x + noteBox.width <= width, 'Long note overflows viewport')
      const friends = page.getByRole('region', { name: 'Bạn bè', exact: true })
      await friends.getByRole('button', { name: 'Xem hồ sơ Bạn 0' }).waitFor()
      check(await friends.locator('li').count() === 4, 'Four friends from API expected')
      const shortcuts = page.getByRole('group', { name: 'Tạo nội dung nhanh' })
      for (const label of ['Ảnh / Video', 'Tạo Story', 'Thêm địa điểm check-in']) await shortcuts.getByRole('button', { name: label, exact: true }).waitFor()
      const highlight = page.getByRole('button', { name: 'Du lịch', exact: true })
      await highlight.waitFor()
      // Highlights use three responsive columns, unlike the fixed-width feed StoryTray.
      const tile = await highlight.boundingBox()
      const strip = await highlight.locator('xpath=ancestor::ul').evaluate(node => {
        const css = getComputedStyle(node)
        return { width: node.clientWidth - parseFloat(css.paddingLeft) - parseFloat(css.paddingRight), gap: parseFloat(css.columnGap) }
      })
      const thumbnail = await highlight.locator(':scope > :first-child').boundingBox()
      check(tile && Math.abs(tile.width - (strip.width - 2 * strip.gap) / 3) <= 2, 'Responsive highlight width: ' + JSON.stringify({tile,strip}))
      check(thumbnail && Math.abs(thumbnail.height - thumbnail.width * 16 / 9) <= 2, 'Highlight thumbnail must keep 9:16: ' + JSON.stringify(thumbnail))
      const thumbnailRadius = await highlight.locator(':scope > :first-child').evaluate(node => getComputedStyle(node).borderTopLeftRadius)
      check(thumbnailRadius === '12px', 'Highlight thumbnail radius must match StoryTray: ' + thumbnailRadius)
      check(await page.getByRole('heading', { name: 'Dòng thời gian', exact: true }).count() === 0, 'Timeline title must be hidden')
      check(await page.getByRole('button', { name: 'Tải lại dòng thời gian' }).count() === 0, 'Refresh button must be hidden')
      const composer = await page.getByRole('region', { name: 'Tạo nội dung mới' }).boundingBox()
      check(composer && Math.abs(composer.width - width) <= 1 && Math.abs(composer.x) <= 1, 'Composer must be full width: ' + JSON.stringify(composer))
      for (const label of ['Xem nhanh', 'Bạn bè', 'Tin nổi bật']) {
        const heading = page.getByRole('heading', { name: label, exact: true })
        check(await heading.evaluate(node => getComputedStyle(node).fontSize) === '18px', 'Section heading size: ' + label)
      }
      await page.screenshot({ path: 'output/playwright/layout/profile-mobile-redesign-' + width + '.png', fullPage: true })
      check(await page.getByText('Khoảnh khắc của bạn', { exact: true }).count() === 0, 'Old timeline intro should not be displayed')
      const picker = page.getByRole('group', { name: 'Nội dung trang cá nhân' })
      await hero.getByRole('button', { name: 'Chỉnh sửa hồ sơ' }).click()
      const editorHeading = page.getByRole('heading', { name: 'Chỉnh sửa trang cá nhân', exact: true })
      await editorHeading.waitFor()
      await page.getByRole('textbox', { name: 'Tên hiển thị', exact: true }).waitFor()
      check(await page.getByRole('dialog', { name: 'Chỉnh sửa hồ sơ' }).count() === 0, 'Mobile editor must be inline')
      await page.getByRole('button', { name: 'Quay lại', exact: true }).click()
      await hero.waitFor()
      await picker.getByRole('button', { name: 'Bài viết', exact: true }).click()
      await page.getByRole('button', { name: 'Chỉnh sửa thông tin' }).click()
      await editorHeading.waitFor()
      await page.getByRole('button', { name: 'Quay lại', exact: true }).click()
      await hero.waitFor()
      await page.getByRole('button', { name: 'Ảnh', exact: true }).click()
      await page.getByRole('region', { name: 'Ảnh', exact: true }).waitFor()
      await page.getByRole('button', { name: 'Video', exact: true }).click()
      await page.getByRole('region', { name: 'Video', exact: true }).waitFor()
      await picker.getByRole('button', { name: 'Giới thiệu', exact: true }).click()
      await page.getByRole('region', { name: 'Giới thiệu', exact: true }).waitFor()
      await picker.getByRole('button', { name: 'Bạn bè', exact: true }).click()
      await page.getByRole('region', { name: 'Bạn bè', exact: true }).getByRole('button', { name: 'Xem hồ sơ Bạn 0' }).waitFor()
      await picker.getByRole('button', { name: 'Bài viết', exact: true }).click()
      await page.getByRole('region', { name: 'Dòng thời gian cá nhân' }).waitFor()
    }
    if (avatarOnly) {
      await context.close()
      continue
    }
    const timeline = page.getByRole('region', { name: 'Dòng thời gian cá nhân' })
    await timeline.locator('article[data-post-id]').nth(14).waitFor()
    check(await timeline.locator('article[data-post-id]').count() === 15, 'First page must have 15 own posts')
    await timeline.getByRole('button', { name: 'Xem bài viết cũ hơn' }).click()
    await timeline.getByText('Khoảnh khắc 1', { exact: true }).waitFor()
    check(await timeline.locator('article[data-post-id]').count() === 17, 'Older own posts missing or duplicated')
    await timeline.locator('article[data-post-id]').first().getByRole('button', { name: 'Thích bài viết', exact: true }).click()
    await page.waitForFunction(() => document.querySelector('.personal-timeline-content article[data-post-id] .post-thread-like[aria-pressed="true"]'))
    check(await timeline.getByRole('textbox', { name: 'Nội dung bài viết' }).count() === 0, 'Composer must open in a popup')
    await timeline.getByRole('button', { name: 'Bạn đang nghĩ gì?', exact: true }).click()
    const popup = page.getByRole('dialog', { name: 'Tạo bài viết', exact: true })
    await popup.waitFor()
    check(await popup.getByRole('button', { name: 'Đăng', exact: true }).isDisabled(), 'Empty post can be submitted')
    const draft = popup.getByRole('textbox', { name: 'Nội dung bài viết' })
    await draft.fill('Bản nháp được giữ khi đăng lỗi')
    await page.keyboard.press('Escape')
    await popup.waitFor({ state: 'hidden' })
    await timeline.getByRole('button', { name: 'Tiếp tục bài viết của bạn...' }).click()
    check(await draft.inputValue() === 'Bản nháp được giữ khi đăng lỗi', 'Closing popup lost draft')
    await page.screenshot({ path: 'output/playwright/layout/profile-popup-' + width + '.png' })
    failCreate = true
    await popup.getByRole('button', { name: 'Đăng', exact: true }).click()
    await popup.getByRole('alert').waitFor()
    check(await draft.inputValue() === 'Bản nháp được giữ khi đăng lỗi', 'Failed create lost draft')
    failCreate = false
    await popup.getByRole('button', { name: 'Ai có thể xem bài viết' }).click()
    await page.getByRole('menuitemradio', { name: 'Chỉ mình tôi' }).click()
    await popup.getByRole('button', { name: 'Đăng', exact: true }).click()
    await timeline.locator('article[data-post-id]').filter({ hasText: 'Bản nháp được giữ khi đăng lỗi' }).waitFor()
    check(posts[0].visibility === 'private', 'Visibility not sent to server')
    await popup.waitFor({ state: 'hidden' })
    await timeline.getByRole('button', { name: 'Bạn đang nghĩ gì?', exact: true }).click()
    check(await draft.inputValue() === '', 'Successful create did not clear draft')
    await popup.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    // Privacy is a dedicated mobile settings page, not part of the identity form.
    await page.getByRole('button', { name: 'Cài đặt trang cá nhân', exact: true }).click()
    await page.getByRole('button', { name: /Quyền hiển thị/ }).click()
    const privacyHeading = page.getByRole('heading', { name: 'Quyền hiển thị', exact: true })
    await privacyHeading.waitFor()
    const searchable = page.getByRole('switch', { name: 'Cho phép tìm bằng tên', exact: true })
    await searchable.waitFor()
    const wasChecked = await searchable.getAttribute('aria-checked')
    const writesBefore = privacyWrites
    await searchable.click()
    await page.waitForFunction(expected => document.querySelector('[role="switch"][aria-label="Cho phép tìm bằng tên"]')?.getAttribute('aria-checked') === expected, String(wasChecked !== 'true'))
    check(privacyWrites === writesBefore + 1, 'Privacy was not saved through the API')
    check(await searchable.getAttribute('aria-checked') !== wasChecked, 'Privacy toggle did not update')
    await page.screenshot({ path: 'output/playwright/layout/profile-editor-' + width + '.png' })
    await page.getByRole('button', { name: 'Quay lại', exact: true }).click()
    await page.getByRole('button', { name: 'Quay lại', exact: true }).click()
    await privacyHeading.waitFor({ state: 'hidden' })
    check(await page.locator('.profile-mobile-full-hero h1').isVisible(), 'Editor navigated away from timeline')
    // Check reload recovery without replacing the existing timeline with fake empty state.
    failList = true
    await page.getByRole('button', { name: 'Cài đặt', exact: true }).click()
    await page.getByRole('button', { name: 'Mở trang cá nhân' }).click()
    await timeline.getByRole('alert').waitFor()
    failList = false
    await timeline.getByRole('alert').getByRole('button', { name: 'Thử lại', exact: true }).click()
    await timeline.getByRole('alert').waitFor({ state: 'detached' })
    check(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1), 'Horizontal overflow at ' + width)
    await page.screenshot({ path: 'output/playwright/layout/personal-timeline-' + width + '.png', fullPage: true })
    await page.getByRole('button', { name: 'Cài đặt', exact: true }).click()
    await page.locator('.profile-edit-card').waitFor()
    await context.close()
    posts = posts.filter(post => post.id !== 100).map(post => ({ ...post, liked: false, likes: 0, myReaction: '' }))
  }
  check(errors.length === 0, errors.join('\n'))
  console.log(visitorOnly ? 'PASS: visitor mobile layout, media tab, full-width posts and navigation; desktop sidebar and navigation' : avatarOnly ? 'PASS: mobile profile colors, avatar navigation, compact overview and centered timeline'
    : 'PASS: profile timeline, pagination, publishing, privacy input, failed drafts, likes, recovery and responsive widths')
} finally {
  await browser?.close()
  server.kill()
}