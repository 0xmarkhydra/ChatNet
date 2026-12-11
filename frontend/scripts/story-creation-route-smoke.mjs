import assert from 'node:assert/strict'
import { chromium } from 'playwright'
const origin = process.argv[2] || 'http://127.0.0.1:5191/'
const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43), sessionId: 'story-route-smoke',
  user: { id: 1, username: 'layout_tester', displayName: 'Layout Tester', email: 'layout@example.com' },
}
const posts = Array.from({ length: 12 }, (_, i) => ({
  id: 100 + i, author: 'minhanh', authorDisplayName: 'Minh Anh',
  content: 'Story navigation fixture ' + i, likes: 0, liked: false, comments: [], visibility: 'public',
  attachments: [], createdAt: '2026-11-05T06:30:00Z',
}))
const browser = await chromium.launch({ headless: true })
try {
  for (const viewport of [{ width: 1440, height: 900 }, { width: 390, height: 844 }]) {
    const context = await browser.newContext({ viewport, serviceWorkers: 'block' })
    const page = await context.newPage()
    await page.addInitScript(value => {
      localStorage.setItem('chatnet-session', JSON.stringify(value))
      window.EventSource = class extends EventTarget { close() {} }
    }, session)
    let postReads = 0
    await page.route(url => url.pathname.startsWith('/api/'), route => {
      const req = route.request(), path = new URL(req.url()).pathname
      if (path === '/api/posts' && req.method() === 'GET') postReads++
      const data = path === '/api/posts' ? posts
        : path === '/api/profile' ? { username: session.user.username, displayName: session.user.displayName, updatedAt: '2026-11-17T00:00:00Z' }
        : path === '/api/preferences' ? { autoTranslate: false, targetLanguage: 'vi', appLocale: 'vi' }
        : path === '/api/i18n/bundle' ? { locale: 'vi', version: 'mock', messages: {} }
        : path === '/api/privacy' ? { searchableByUsername: true, searchableByName: true } : []
      return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(data) })
    })
    await page.goto(new URL('/?feed=all#story-test', origin).href, { waitUntil: 'domcontentloaded' })
    const feed = page.locator('.feed-view.social-feed')
    const create = feed.locator('[data-slot="story-card"]').first()
    const dialog = page.locator('[data-slot="story-creation-hub"]')
    await create.waitFor({ state: 'visible', timeout: 30000 })
    await feed.locator('[data-slot="threads-feed"]').waitFor({ timeout: 30000 })
    await feed.getByText('Story navigation fixture 0', { exact: true }).waitFor({ timeout: 30000 })
    await page.waitForTimeout(400)
    await feed.evaluate(el => { el.scrollTop = 24 })
    await create.scrollIntoViewIfNeeded()
    await page.waitForTimeout(300)
    const before = await feed.evaluate(el => {
      const card = el.querySelector('[data-slot="story-card"]')
      const rect = n => {const r = n.getBoundingClientRect();return [r.x,r.y,r.width,r.height]}
      const state = { feed:el, card, post:el.querySelector('[data-slot="threads-feed"]'), scroll:el.scrollTop, rect:rect(el), cardRect:rect(card), frame:0, changes:[] }
      window.__storyRouteSmoke = state
      const sample = () => {
        const current = document.querySelector('.feed-view.social-feed')
        if (current !== state.feed || !state.card.isConnected || !state.post.isConnected) state.changes.push('remount')
        else if (Math.abs(current.scrollTop-state.scroll)>.5 || rect(current).some((v,i)=>Math.abs(v-state.rect[i])>.5) || rect(state.card).some((v,i)=>Math.abs(v-state.cardRect[i])>.5)) state.changes.push('layout or scroll')
        state.frame = requestAnimationFrame(sample)
      }
      sample()
      return { scroll:state.scroll, rect:state.rect, card:state.cardRect, url:location.pathname+location.search+location.hash }
    })
    const beforeReads = postReads
    for (const close of ['backdrop','button','escape','history']) {
      await create.click()
      await dialog.waitFor({ state: 'visible' })
      await page.waitForURL('**/stories/create')
      await page.waitForTimeout(250)
      assert.equal(await dialog.count(),1)
      if (close === 'backdrop') await page.mouse.click(4,4)
      else if (close === 'button') await dialog.locator('header button').click()
      else if (close === 'escape') await page.keyboard.press('Escape')
      else await page.goBack()
      await dialog.waitFor({state:'detached',timeout:5000})
      await page.waitForTimeout(350)
      assert.equal(await dialog.count(),0,'modal reopened after '+close)
      assert.equal(new URL(page.url()).pathname+new URL(page.url()).search+new URL(page.url()).hash,before.url)
    }
    const result = await page.evaluate(() => {
      const s=window.__storyRouteSmoke
      cancelAnimationFrame(s.frame)
      return { changes:[...new Set(s.changes)], samplesWithChange:s.changes.length, sameFeed:document.querySelector('.feed-view.social-feed')===s.feed, scroll: s.feed.scrollTop }
    })
    console.log(JSON.stringify({viewport,before,result,postReads:postReads-beforeReads}))
    assert.deepEqual(result.changes,[],'Feed must not move or remount on any animation frame')
    assert.equal(result.sameFeed,true)
    assert.equal(postReads-beforeReads,0,'opening Story should not fetch Feed again')
    await context.close()
  }
} finally { await browser.close() }
