import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { resolve } from 'node:path'
import { setTimeout as delay } from 'node:timers/promises'

const port = await new Promise((resolvePort, reject) => {
  const socket = createServer()
  socket.once('error', reject)
  socket.listen(0, '127.0.0.1', () => {
    const { port: value } = socket.address()
    socket.close(() => resolvePort(value))
  })
})
const origin = 'http://127.0.0.1:' + port
const vite = spawn(process.execPath, [resolve('node_modules/vite/bin/vite.js'), '--host', '127.0.0.1', '--port', String(port), '--strictPort'], { stdio: ['ignore', 'pipe', 'pipe'] })
let serverLogs = ''
vite.stdout.on('data', data => { serverLogs += data })
vite.stderr.on('data', data => { serverLogs += data })
const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43),
  sessionId: 'responsive-rail-smoke',
  user: { id: 1, username: 'layout_tester', displayName: 'Layout Tester', email: 'layout@example.com' },
}
const conversations = [
  { id: 1, name: 'minhanh', type: 'direct', otherUserId: 2, otherUsername: 'minhanh', memberCount: 2, unreadCount: 0, lastMessage: 'Tin nhắn mới', online: true, createdAt: '2026-10-02T07:00:00Z', lastMessageAt: '2026-10-02T07:00:00Z' },
  { id: 2, name: 'hoangnam', type: 'direct', otherUserId: 3, otherUsername: 'hoangnam', memberCount: 2, unreadCount: 0, lastMessage: 'Đã nhận được', online: false, createdAt: '2026-10-01T07:00:00Z', lastMessageAt: '2026-10-01T07:00:00Z' },
]
const responseHeaders = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'Authorization, Content-Type' }
let browser
try {
  let ready = false
  for (let i = 0; i < 80; i++) {
    if (vite.exitCode !== null) throw new Error('Vite exited: ' + serverLogs)
    try { if ((await fetch(origin)).ok) { ready = true; break } } catch { /* wait for Vite */ }
    await delay(200)
  }
  assert.ok(ready, 'Vite did not start: ' + serverLogs)
  browser = await chromium.launch({ headless: true, channel: 'chrome' })
  for (const width of [390, 768, 1024, 1440]) {
    const page = await browser.newPage({ viewport: { width, height: 844 } })
    try {
      await page.emulateMedia({ reducedMotion: 'reduce' })
      await page.addInitScript(value => localStorage.setItem('chatnet-session', JSON.stringify(value)), session)
      await page.route(url => url.pathname.startsWith('/api/'), async route => {
        const request = route.request()
        const url = new URL(request.url())
        const path = url.pathname
        const data = path === '/api/conversations' ? conversations
          : path === '/api/friends' ? []
          : path === '/api/profile' ? { username: session.user.username, displayName: session.user.displayName, updatedAt: '2026-11-17T00:00:00Z' }
          : path === '/api/preferences' ? { autoTranslate: false, targetLanguage: 'vi', appLocale: 'vi' }
          : path === '/api/conversation-categories' ? ['Bạn bè', 'Công việc', 'Gia đình', 'Trả lời sau', 'Thư mục dài để kiểm tra cuộn ngang'].map((name, index) => ({ id: index + 1, name, color: 'blue' }))
          : path.endsWith('/messages') ? []
          : path === '/api/events' ? null : []
        if (path === '/api/events') {
          await route.fulfill({ status: 200, headers: responseHeaders, contentType: 'text/event-stream', body: ': connected\n\n' })
          return
        }
        await route.fulfill({ status: 200, headers: responseHeaders, contentType: 'application/json', body: JSON.stringify(data) })
      })
      const errors = []
      page.on('pageerror', error => errors.push(error.message))
      // Vite compiles modules on first use (60+ s on a cold cache); HTML commit is not readiness, so wait for the row.
      await page.goto(origin + '/chat', { waitUntil: 'commit' })
      const compact = width <= 760
      const rail = page.locator(compact ? '.conversation-avatar-rail' : '.desktop-conversation-rail')
      const row = rail.locator(compact ? '.conversation-avatar-rail-item' : '.desktop-conversation-rail-row button').first()
      await row.waitFor({ state: 'visible', timeout: 90000 })
      assert.equal(await rail.isVisible(), true, 'Current conversation rail must be visible at ' + width)
      const tabs = rail.locator('.chat-inbox-folder-tabs')
      await tabs.locator('button').nth(5).waitFor({ state: 'attached' })
      const tabLayout = await tabs.evaluate(strip => {
        const buttons = [...strip.querySelectorAll('button')]
        const style = getComputedStyle(buttons[0])
        return {
          width: strip.clientWidth,
          scrollWidth: strip.scrollWidth,
          parentWidth: strip.parentElement.clientWidth,
          padding: parseFloat(style.paddingLeft),
          height: buttons[0].getBoundingClientRect().height,
          gap: buttons[1].getBoundingClientRect().left - buttons[0].getBoundingClientRect().right,
          selected: strip.querySelectorAll('button[aria-pressed="true"]').length,
        }
      })
      assert.ok(tabLayout.padding >= 10 && tabLayout.height >= 34 && tabLayout.gap >= 3, 'Folder buttons must retain spacing at ' + width + ': ' + JSON.stringify(tabLayout))
      assert.ok(tabLayout.width <= tabLayout.parentWidth && tabLayout.scrollWidth > tabLayout.width, 'Long folder lists must scroll within the rail at ' + width)
      assert.equal(tabLayout.selected, 1, 'Exactly one folder selected')
      const selectedFolder = await tabs.locator('button[aria-pressed="true"]').textContent()
      const tabBounds = await tabs.boundingBox()
      assert.ok(tabBounds)
      // Real mouse input rather than just asserting scrollWidth.
      const dragX = tabBounds.x + tabBounds.width - 30
      const dragY = tabBounds.y + tabBounds.height / 2
      await page.mouse.move(dragX, dragY)
      await page.mouse.down()
      await page.mouse.move(dragX - 120, dragY, { steps: 12 })
      await page.mouse.up()
      assert.ok(await tabs.evaluate(strip => strip.scrollLeft) > 0, 'Mouse drag must scroll the folders at ' + width)
      assert.equal(await tabs.locator('button[aria-pressed="true"]').textContent(), selectedFolder, 'Drag must not select another folder')
      await page.mouse.move(tabBounds.x + 30, dragY)
      await page.mouse.down()
      await page.mouse.move(tabBounds.x + 180, dragY, { steps: 12 })
      await page.mouse.up()
      assert.equal(await tabs.evaluate(strip => strip.scrollLeft), 0, 'Dragging right returns to first folder')
      await page.mouse.move(tabBounds.x + tabBounds.width / 2, dragY)
      await page.mouse.wheel(0, 160)
      await page.waitForFunction(strip => strip.scrollLeft > 0, await tabs.elementHandle(), { timeout: 4000 })
      await tabs.locator('button').last().click()
      assert.equal(await tabs.locator('button').last().getAttribute('aria-pressed'), 'true', 'A normal click must still select the folder')
      await tabs.locator('button').first().click()
      assert.equal(await tabs.locator('button').first().getAttribute('aria-pressed'), 'true', 'Selecting all restores the inbox')
      assert.deepEqual(await tabs.locator('button').evaluateAll(buttons => buttons.slice(0, 3).map(button => button.dataset.folderKey)), ['all', 'groups', 'unread'])
      await tabs.locator('[data-folder-key="unread"]').click()
      assert.equal(await tabs.locator('[data-folder-key="unread"]').getAttribute('aria-pressed'), 'true')
      const unreadEmpty = rail.locator('.chat-rail-empty-state[data-empty-kind="unread"]')
      await unreadEmpty.waitFor({ state: 'visible' })
      assert.equal(await unreadEmpty.locator('img[src="/stickers/sovi/clean/sovi-ok.webp"]').count(), 1)
      assert.equal(await unreadEmpty.locator('img').evaluate(element => getComputedStyle(element).animationName), 'none', 'Reduced motion must disable mascot animation')
      await unreadEmpty.locator('button').click()
      assert.equal(await tabs.locator('[data-folder-key="all"]').getAttribute('aria-pressed'), 'true')
      await tabs.locator('[data-folder-key="groups"]').click()
      assert.equal(await tabs.locator('[data-folder-key="groups"]').getAttribute('aria-pressed'), 'true')
      await rail.locator('.chat-rail-empty-state[data-empty-kind="groups"]').waitFor({ state: 'visible' })
      await tabs.locator('[data-folder-key="all"]').click()
      assert.equal(await rail.locator('.chat-rail-empty-state').count(), 0, 'No empty state in a populated inbox')
      const menuTrigger = compact ? page.locator('.appbar-icon-button[popovertarget]').first() : rail.locator('.conversation-rail-menu-trigger')
      await menuTrigger.click()
      const menu = page.locator('.conversation-rail-menu-popover:popover-open')
      assert.equal(await menu.locator('.conversation-rail-menu-item[aria-pressed]').count(), 0, 'Legacy filters must be absent from the menu')
      await menu.locator('.category-manager-direct').click()
      const manager = page.locator('dialog.category-manager[open]')
      await manager.waitFor({ state: 'visible' })
      await manager.locator('[data-folder-key="unread"] button').first().click()
      assert.deepEqual(await tabs.locator('button').evaluateAll(buttons => buttons.slice(0, 3).map(button => button.dataset.folderKey)), ['all', 'unread', 'groups'])
      assert.deepEqual(await page.evaluate(() => JSON.parse(localStorage.getItem('chatnet:folder-order:1')).slice(0, 3)), ['all', 'unread', 'groups'])
      await manager.locator('.category-dialog-header > button').click()
      if (width === 1440) {
        await page.reload()
        await tabs.locator('[data-folder-key="category:5"]').waitFor({ state: 'attached' })
        assert.deepEqual(await tabs.locator('button').evaluateAll(buttons => buttons.slice(0, 3).map(button => button.dataset.folderKey)), ['all', 'unread', 'groups'], 'Folder order must survive reload')
      }
      const rowElement = compact ? row : rail.locator('.desktop-conversation-rail-row').first()
      assert.equal(await rowElement.locator('time').count(), 1, 'Render exactly one timestamp per conversation at ' + width)
      const hiddenLegacy = page.locator('.conversation-sidebar.social-chat-list')
      if (compact) assert.equal(await hiddenLegacy.isVisible(), false, 'Legacy list must remain hidden on mobile')
      const bounds = await row.boundingBox()
      assert.ok(bounds && bounds.width > 0 && bounds.x >= -1 && bounds.x + bounds.width <= width + 1, 'Rail row must fit viewport at ' + width)
      const screen = await page.evaluate(() => ({ document: document.documentElement.scrollWidth, viewport: innerWidth }))
      assert.ok(screen.document <= screen.viewport + 1, 'Horizontal scroll at ' + width + ': ' + JSON.stringify(screen))
      await row.click()
      await page.locator('.messenger-layout.has-active').waitFor({ timeout: 12000 })
      assert.equal(await page.locator('.messenger-layout.has-active').count(), 1, 'Selecting a conversation must preserve chat shell')
      const shell = await page.locator('.app-shell').boundingBox()
      assert.ok(shell && shell.width <= width + 1, 'Chat shell must fit viewport after selection')
      // Navigate through the actual app, then return through browser history.
      if (compact) await page.goto(origin + '/contacts')
      else await page.locator('.app-sidebar').getByRole('button', { name: 'Danh bạ' }).click()
      await page.waitForURL(url => url.pathname.startsWith('/contacts'))
      await page.goBack({ waitUntil: 'domcontentloaded' })
      await page.waitForURL(url => url.pathname === '/chat' || url.pathname.startsWith('/chat/'), { timeout: 8000 })
      // On mobile an active chat intentionally hides the avatar rail. Either
      // the list or the conversation pane must be visible after Back.
      const restored = await page.waitForFunction(compactView => {
        const selectors = compactView
          ? ['.conversation-avatar-rail', '.conversation-panel']
          : ['.desktop-conversation-rail']
        return selectors.some(selector => {
          const element = document.querySelector(selector)
          if (!element) return false
          const style = getComputedStyle(element)
          return style.display !== 'none' && style.visibility !== 'hidden' &&
            element.getBoundingClientRect().width > 0 && element.getBoundingClientRect().height > 0
        })
      }, compact, { timeout: 8000 })
      assert.ok(restored, 'Chat must restore the appropriate responsive panel after navigation')
      assert.deepEqual(errors, [], 'No uncaught browser errors: ' + errors.join('; '))
      console.log('PASS chat rail layout, navigation, and viewport: ' + width + 'px')
    } finally {
      await page.close()
    }
  }
} finally {
  await browser?.close()
  vite.kill()
}