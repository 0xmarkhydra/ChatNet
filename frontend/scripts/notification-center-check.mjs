import assert from 'node:assert/strict'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createServer } from 'vite'
import { chromium } from 'playwright'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
let server, browser
try {
  server = await createServer({ root, server: { host: '127.0.0.1', port: 0 }, logLevel: 'error' })
  await server.listen()
  const origin = 'http://127.0.0.1:' + server.httpServer.address().port
  browser = await chromium.launch({ headless: true })
  const page = await browser.newPage({ viewport: { width: 1280, height: 850 }, serviceWorkers: 'block' })
  const errors = [], calls = []
  page.on('pageerror', error => errors.push(error.message))
  const session = {
    token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
    refreshToken: 'r'.repeat(43), sessionId: 'notification-center-test',
    user: { id: 1, username: 'viewer', displayName: 'Viewer', email: 'viewer@example.invalid' },
  }
  await page.addInitScript(data => {
    localStorage.setItem('chatnet-session', JSON.stringify(data))
    class Events extends EventTarget { constructor() { super(); setTimeout(() => this.onopen?.(), 20) } close() {} }
    window.EventSource = Events
  }, session)
  const base = { author: 'an', authorDisplayName: 'An', postId: 10, createdAt: '2026-12-04T08:00:00Z' }
  let notifications = [
    {...base, id: 1, kind: 'reaction'},
    {...base, id: 2, kind: 'reaction', author: 'binh', authorDisplayName: 'Bình'},
    {...base, id: 3, kind: 'reply'},
    {...base, id: 4, kind: 'group_activity', postId: 0, conversationId: 70, activityId: 9},
    {...base, id: 5, kind: 'mention', createdAt: '2026-12-03T08:00:00Z'},
  ]
  await page.route(url => url.pathname.startsWith('/api/'), async route => {
    const request = route.request(), path = new URL(request.url()).pathname
    const json = value => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(value) })
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204 })
    if (path === '/api/preferences') return json({ appLocale: 'vi', targetLanguage: 'en', autoTranslate: false })
    if (path === '/api/preferences/translation') return json({ targetLanguage: 'en', autoTranslate: false })
    if (path === '/api/push/config') return json({ configured: false })
    if (path === '/api/conversations/memberships') return json({ ids: [], nextAfter: null })
    if (path === '/api/feed/mentions') return json(notifications)
    if (request.method() === 'POST' && path.startsWith('/api/feed/mentions/')) {
      calls.push(path)
      const now = new Date().toISOString()
      if (path.endsWith('/read-all')) notifications = notifications.map(n => ({...n, readAt: now}))
      else {
        const [, id, action] = path.match(/mentions\/(\d+)\/(read|unread|hide)$/)
        if (action === 'hide') notifications = notifications.filter(n => n.id !== Number(id))
        else notifications = notifications.map(n => n.id === Number(id) ? {...n, readAt: action === 'read' ? now : null} : n)
      }
      return route.fulfill({ status: 204 })
    }
    return json([])
  })
  await page.goto(origin + '/notifications')
  const rows = page.locator('[data-notification-key]')
  await rows.first().waitFor({ timeout: 20000 })
  assert.equal(await rows.count(), 5)
  assert.ok(await page.getByText('2 thông báo liên quan', { exact: true }).isVisible())
  assert.ok(await page.getByText('đã tạo hoạt động trong nhóm', { exact: true }).first().isVisible())
  for (const width of [320, 390, 768, 1280]) {
    await page.setViewportSize({ width, height: 850 })
    const layout = await page.locator('.np-screen').evaluate(el => ({ width: el.clientWidth, scroll: el.scrollWidth, page: document.documentElement.scrollWidth, viewport: innerWidth }))
    assert.ok(layout.scroll <= layout.width + 3 && layout.page <= layout.viewport + 3, JSON.stringify({ width, layout }))
    console.log('PASS notification layout ' + width + 'px')
  }
  await page.getByRole('tab', { name: 'Nhắc đến' }).click()
  assert.equal(await rows.count(), 1)
  await page.getByRole('tab', { name: 'Tất cả' }).click()
  await page.getByRole('button', { name: 'Đánh dấu tất cả đã đọc' }).click()
  await page.waitForFunction(() => document.querySelectorAll('.np-notification-row.is-read').length === 5)
  await page.getByRole('tab', { name: 'Chưa đọc' }).click()
  assert.equal(await rows.count(), 0)
  await page.getByRole('tab', { name: 'Tất cả' }).click()
  const row = page.locator('[data-notification-key="mention:1"]').locator('..')
  await row.locator('summary').click()
  await row.getByRole('button', { name: 'Đánh dấu chưa đọc' }).click()
  await page.waitForFunction(() => !document.querySelector('[data-notification-key="mention:1"]').classList.contains('is-read'))
  await row.getByRole('button', { name: 'Ẩn thông báo' }).click()
  await page.waitForFunction(() => !document.querySelector('[data-notification-key="mention:1"]'))
  assert.equal(await rows.count(), 4)
  assert.deepEqual(calls, ['/api/feed/mentions/read-all', '/api/feed/mentions/1/unread', '/api/feed/mentions/1/hide'])
  assert.deepEqual(errors, [])
  console.log('PASS notification grouping, filter, mark all read, unread and hide on the real React route')
} finally {
  await browser?.close()
  await server?.close()
}
