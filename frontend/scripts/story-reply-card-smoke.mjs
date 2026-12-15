import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { createServer } from 'vite'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const vite = await createServer({ root, server: { host: '127.0.0.1', port: 5291, strictPort: false } })
await vite.listen()
const origin = 'http://127.0.0.1:' + vite.httpServer.address().port
const browser = await chromium.launch({ headless: true })
const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43), sessionId: 'story-card-smoke',
  user: { id: 1, username: 'layout_tester', displayName: 'Layout Tester', email: 'layout@example.com' },
}
const conversation = { id: 12, type: 'direct', name: 'Minh Anh', otherUserId: 2, otherUsername: 'minhanh', memberCount: 2, unreadCount: 0, online: false, lastMessage: 'QA message', createdAt: '2026-11-05T06:30:00Z', lastMessageAt: '2026-11-05T06:30:00Z' }
const baseStory = { author: 'minhanh', authorDisplayName: 'Minh Anh', createdAt: '2026-12-08T10:00:00Z', expiresAt: '2099-01-01T00:00:00Z' }
const stories = [
  { ...baseStory, id: 29, attachment: { storageRef: 'test/image', name: 'QA', sizeBytes: 1000, contentType: 'image/svg+xml', kind: 'image', url: origin + '/story-reply-preview.svg' } },
  { ...baseStory, id: 30, author: 'layout_tester', authorDisplayName: 'Layout Tester', text: 'Text Story fixture', background: 'berry' },
  { ...baseStory, id: 31, attachment: { storageRef: 'test/video', name: 'QA video', sizeBytes: 1000, contentType: 'video/mp4', kind: 'video', url: origin + '/never-fetch-video.mp4' } },
]
const message = (id, text, extras = {}) => ({ id, conversationId: 12, senderId: 1, sender: 'layout_tester', text, attachments: [], createdAt: new Date(Date.UTC(2026,11,8,11,0,id)).toISOString(), ...extras })
const messages = [
  message(1, 'Legacy reply stays plain'),
  message(2, 'QA image reply', { replyToStoryId: 29 }),
  message(3, 'QA incoming text reply', { senderId: 2, sender: 'minhanh', replyToStoryId: 30 }),
  message(4, 'QA video reply', { replyToStoryId: 31 }),
  message(5, 'QA unavailable reply', { replyToStoryId: 999 }),
  message(6, 'QA mismatched author', { replyToStoryId: 30 }),
  message(7, '', { replyToStoryId: 29, deleted: true }),
]
try {
  for (const viewport of [{ width: 1440, height: 900 }, { width: 390, height: 844 }]) {
    const context = await browser.newContext({ viewport, serviceWorkers: 'block', reducedMotion: 'reduce' })
    const page = await context.newPage()
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    await page.addInitScript(({ session }) => {
      localStorage.setItem('chatnet-session', JSON.stringify(session))
      localStorage.setItem('chatnet:outbox:v2:1:qa-story-queued', JSON.stringify({ sessionId: session.sessionId, item: { clientId: 'qa-story-queued', conversationId: 12, replyToStoryId: 29, text: 'QA failed reply', attachments: [], status: 'failed', error: 'QA retry', createdAt: '2026-12-08T11:03:00Z' } }))
      window.EventSource = class extends EventTarget { close() {} }
    }, { session })
    let permitted = true
    let videoReads = 0
    await page.route('**/story-reply-preview.svg', route => route.fulfill({ contentType: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="80"><rect width="48" height="80" fill="#508b9e"/></svg>' }))
    await page.route('**/never-fetch-video.mp4', route => { videoReads++; return route.abort() })
    await page.route(url => url.pathname.startsWith('/api/'), async route => {
      const req = route.request()
      const path = new URL(req.url()).pathname
      const json = data => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(data) })
      if (path === '/api/stories/references') {
        const ids = new URL(req.url()).searchParams.get('ids').split(',').map(Number)
        if (ids.length === 1 && ids[0] === 29) await new Promise(resolve => setTimeout(resolve, 900))
        return json(stories.filter(s => ids.includes(s.id) && (permitted || s.id !== 29)))
      }
      if (path.endsWith('/e2ee/status')) return json({ mode: 'legacy' })
      if (path === '/api/conversations/12/messages') return json(messages)
      if (path === '/api/conversations/12') return json(conversation)
      return json(path === '/api/profile' ? { username: session.user.username, displayName: session.user.displayName, updatedAt: '2026-11-17T00:00:00Z' }
        : path === '/api/preferences' ? { autoTranslate: false, targetLanguage: 'vi', appLocale: 'vi' }
        : path === '/api/i18n/bundle' ? { locale: 'vi', version: 'mock', messages: {} }
        : path === '/api/stories' ? (permitted ? stories : stories.filter(s => s.id !== 29))
        : path === '/api/conversations' ? [conversation]
        : path === '/api/privacy' ? { searchableByUsername: true, searchableByName: true } : [])
    })
    try {
      await page.goto(origin + '/chat/12', { waitUntil: 'domcontentloaded' })
      const card = id => page.locator('[data-message-id="' + id + '"] [data-slot="story-reply-card"]')
      await card(2).waitFor({ timeout: 30000 })
      await page.waitForFunction(() => document.querySelector('[data-message-id="2"] [data-preview-state="ready"]'))
      assert.equal(await page.locator('[data-slot="story-reply-card"]').count(), 6)
      assert.equal(await card(1).count(), 0)
      assert.equal(await card(7).count(), 0)
      assert.equal(await card(2).locator('img').count(), 1)
      assert.equal(await card(3).getByText('Text Story fixture').count(), 1)
      assert.equal(await card(4).locator('img,video').count(), 0)
      assert.equal(videoReads, 0)
      assert.equal(await card(5).locator('button').isDisabled(), true)
      assert.equal(await card(6).locator('button').isDisabled(), true)
      assert.equal(await page.locator('.chat-outbox-message [data-slot="story-reply-card"]').count(), 1)
      const timeline = page.locator('.chat-message-scroll')
      await card(2).locator('button').scrollIntoViewIfNeeded()
      const before = await timeline.evaluate(el => { window.__replyTimeline = el; return el.scrollTop })
      await card(2).locator('button').click()
      await page.waitForURL('**/stories/29')
      const fallback = page.locator('[data-slot="story-route-stage"]')
      await fallback.waitFor()
      const loadingBox = await fallback.boundingBox()
      assert.ok(loadingBox)
      assert.equal(await fallback.locator('[data-slot="skeleton"]').count(), 4)
      assert.equal(await fallback.locator('img,video').count(), 0)
      await page.locator('[data-slot="story-viewer"]').waitFor({ timeout: 10000 })
      const viewerBox = await page.locator('[data-slot="story-viewer"] section').first().boundingBox()
      assert.ok(viewerBox)
      for (const key of ['x', 'y', 'width', 'height']) assert.ok(Math.abs(loadingBox[key] - viewerBox[key]) <= 1, `Story loading stage ${key} changed: ${loadingBox[key]} -> ${viewerBox[key]}`)
      console.log(JSON.stringify({ viewport, loadingBox, viewerBox, stableStoryStage: true }))
      assert.equal(await timeline.evaluate(el => el === window.__replyTimeline), true)
      const draft = 'QA unsent private draft'
      await page.locator('[data-slot="story-reply-composer"] input').fill(draft)
      assert.equal(await page.evaluate(value => [localStorage, sessionStorage].some(storage =>
        Object.keys(storage).some(key => storage.getItem(key)?.includes(value))), draft), false)
      await page.goBack()
      await page.waitForURL('**/chat/12')
      await page.locator('[data-slot="story-viewer"]').waitFor({ state: 'detached' })
      assert.equal(await timeline.evaluate(el => el === window.__replyTimeline), true)
      assert.ok(Math.abs(await timeline.evaluate(el => el.scrollTop) - before) <= 1)
      await card(2).locator('button').click()
      await page.waitForURL('**/stories/29')
      await page.locator('[data-slot="story-viewer"]').waitFor()
      assert.equal(await page.locator('[data-slot="story-reply-composer"] input').inputValue(), draft)
      permitted = false
      await page.evaluate(() => window.dispatchEvent(new Event('chatnet:privacy-updated')))
      await page.locator('[data-slot="story-viewer"]').waitFor({ state: 'detached' })
      await page.waitForFunction(() => document.querySelector('[data-message-id="2"] [data-preview-state="unavailable"]'))
      assert.equal(await page.locator('[data-slot="story-media"]').count(), 0)
      await page.goBack()
      await page.waitForURL('**/chat/12')
      assert.equal(await page.getByText('QA image reply', { exact: true }).count(), 1)
      assert.equal(await timeline.evaluate(el => el === window.__replyTimeline), true)
      assert.equal(await card(2).locator('img').count(), 0)
      assert.equal(await card(2).locator('button').isDisabled(), true)
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)
      assert.ok(overflow <= 1, 'No horizontal page overflow: ' + overflow)
      assert.deepEqual(errors, [])
      console.log(JSON.stringify({ viewport, cards: 6, photo: true, text: true, videoWithoutDownload: true, expiredOrUnavailable: true, authorMismatch: true, recalled: true, failedOutbox: true, sameTimeline: true, scrollDelta: 0, revokedPreview: true, draftAfterReopen: true, noPlaintextStorage: true, overflow, errors }))
    } finally { await context.close() }
  }
} finally { await browser.close(); await vite.close() }
