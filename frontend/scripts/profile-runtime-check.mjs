// Focused browser regression: profile paging, retry and current composer accessibility.
// Network is mocked; unhandled writes are rejected.
import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { fileURLToPath } from 'node:url'
import { setTimeout as delay } from 'node:timers/promises'

const root = fileURLToPath(new URL('../', import.meta.url))
const port = await new Promise((resolve, reject) => {
  const probe = createServer()
  probe.once('error', reject)
  probe.listen(0, '127.0.0.1', () => { const p = probe.address().port; probe.close(() => resolve(p)) })
})
const origin = 'http://127.0.0.1:' + port
const server = spawn(process.execPath, ['node_modules/vite/bin/vite.js', '--host', '127.0.0.1', '--port', String(port), '--strictPort'], {
  cwd: root, stdio: ['ignore', 'pipe', 'pipe'],
  env: { ...process.env, VITE_API_URL: origin, VITE_API_PROXY: '0', CHATNET_API_PROXY_TARGET: '' },
})
let logs = ''
server.stdout.on('data', d => { logs += d })
server.stderr.on('data', d => { logs += d })
const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43), sessionId: 'profile-runtime-check',
  user: { id: 1, username: 'tester', displayName: 'Tester', email: 't@example.invalid' },
}
const posts = Array.from({ length: 17 }, (_, i) => ({
  id: 17 - i, author: 'tester', content: 'Runtime post ' + (17 - i),
  visibility: 'private', likes: 0, liked: false, comments: [], attachments: [],
  createdAt: '2026-12-11T05:00:00Z',
}))
let browser
try {
  let ready = false
  for (let i = 0; i < 70; i++) {
    if (server.exitCode !== null) throw Error(logs)
    try { if ((await fetch(origin)).ok) { ready = true; break } } catch {}
    await delay(200)
  }
  assert.ok(ready, logs)
  for (const channel of [undefined, 'msedge', 'chrome']) {
    try { browser = await chromium.launch({ headless: true, ...(channel ? { channel } : {}) }); break }
    catch (error) { if (!/doesn't exist|not found|Executable/.test(String(error))) throw error }
  }
  assert.ok(browser, 'No browser available')
  for (const width of [390, 1440]) {
    const context = await browser.newContext({ viewport: { width, height: 844 }, locale: 'vi-VN', serviceWorkers: 'block' })
    await context.addInitScript(s => {
      localStorage.setItem('chatnet-session', JSON.stringify(s))
      class MockEventSource extends EventTarget { constructor() { super(); setTimeout(() => this.onopen?.(), 50) } close() {} }
      window.EventSource = MockEventSource
    }, session)
    const page = await context.newPage()
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    let fail = true
    await context.route(url => url.pathname.startsWith('/api/'), async route => {
      const req = route.request()
      const url = new URL(req.url())
      const path = url.pathname
      const reply = (data, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(data) })
      if (path === '/api/events') return route.fulfill({ status: 200, contentType: 'text/event-stream', body: ': connected\n\n' })
      if (req.method() !== 'GET') return route.abort()
      if (path === '/api/profile') return reply({ ...session.user, avatarSet: false, coverSet: false })
      if (path === '/api/profile/note') return reply({ note: null })
      if (path === '/api/preferences' || path === '/api/preferences/translation') return reply({ appLocale: 'vi', autoTranslate: false, targetLanguage: 'vi' })
      if (path === '/api/i18n/bundle') return reply({ locale: 'vi', version: 'mock', messages: {} })
      if (path === '/api/push/config') return reply({ configured: false })
      if (path === '/api/conversations/memberships') return reply({ ids: [], nextAfter: null })
      if (path === '/api/conversations/unread') return reply({ unreadCount: 0 })
      if (path === '/api/posts' && url.searchParams.get('scope') === 'mine') {
        if (fail) return reply({ error: 'offline' }, 503)
        const before = Number(url.searchParams.get('before') || 0)
        return reply(posts.filter(post => !before || post.id < before).slice(0, Number(url.searchParams.get('limit') || 15)))
      }
      return reply([])
    })
    await page.goto(origin + '/tester')
    const timeline = width <= 760 ? page.getByRole('region', { name: 'Dòng thời gian cá nhân' }) : page.locator('[data-slot="profile-timeline"]')
    const failure = timeline.getByRole('alert').filter({ hasText: 'Không tải được dòng thời gian' })
    await failure.waitFor()
    fail = false
    await failure.getByRole('button', { name: 'Thử lại', exact: true }).click()
    const cards = timeline.locator('article[data-post-id]')
    await cards.nth(14).waitFor()
    assert.equal(await cards.count(), 15)
    const shortcuts = timeline.getByRole('group', { name: 'Tạo nội dung nhanh' })
    for (const name of ['Ảnh / Video', 'Tạo Story', 'Thêm địa điểm check-in']) await shortcuts.getByRole('button', { name, exact: true }).waitFor()
    await timeline.getByRole('button', { name: 'Xem bài viết cũ hơn' }).click()
    await timeline.getByText('Runtime post 1', { exact: true }).waitFor()
    assert.equal(await cards.count(), 17)
    assert.equal(new Set(await cards.evaluateAll(nodes => nodes.map(node => node.getAttribute('data-post-id')))).size, 17)
    assert.deepEqual(errors, [])
    console.log('PASS profile runtime retry, paging and composer shortcuts at ' + width + 'px (mocked network)')
    await context.close()
  }
} finally {
  await browser?.close()
  server.kill()
}
