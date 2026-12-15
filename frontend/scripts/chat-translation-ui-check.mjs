import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'
import { setTimeout as sleep } from 'node:timers/promises'

process.chdir(fileURLToPath(new URL('..', import.meta.url)))
const port = await new Promise(resolvePort => {
  const server = createServer()
  server.listen(0, '127.0.0.1', () => {
    const number = server.address().port
    server.close(() => resolvePort(number))
  })
})
const origin = `http://127.0.0.1:${port}`
const vite = spawn(process.execPath, [resolve('node_modules/vite/bin/vite.js'),
  '--host', '127.0.0.1', '--port', String(port), '--strictPort'], { stdio: 'ignore' })
let browser
try {
  let started = false
  for (let i = 0; i < 80; i++) {
    try { started = (await fetch(origin)).ok; if (started) break } catch {}
    await sleep(100)
  }
  assert.ok(started, 'Vite must start')
  for (const channel of [undefined, 'msedge', 'chrome']) {
    try { browser = await chromium.launch({ headless: true, ...(channel ? { channel } : {}) }); break }
    catch (error) { if (!String(error).includes("doesn't exist") && !String(error).includes('not found')) throw error }
  }
  assert.ok(browser, 'Chromium browser must be available')
  const short99 = 'a'.repeat(99)
  const short100 = 'b'.repeat(100)
  const long101 = 'c'.repeat(101)
  const textById = { 11: short99, 12: short100, 13: long101 }

  for (const autoTranslate of [true, false]) {
    const ctx = await browser.newContext({ viewport: { width: 1400, height: 900 }, locale: 'vi-VN', serviceWorkers: 'block' })
    const session = {
      token: 'mock.' + Buffer.from(JSON.stringify({exp:4102444800})).toString('base64url') + '.signed',
      refreshToken: 'r'.repeat(43), sessionId: 'translation-ui-'+String(autoTranslate),
      user: { id: 1, username: 'viewer', displayName: 'Người xem', email: 'viewer@example.invalid' },
    }
    await ctx.addInitScript(data => {
      localStorage.setItem('chatnet-session', JSON.stringify(data))
      class Events extends EventTarget { constructor(){super();setTimeout(()=>this.onopen?.(),50)} close(){} }
      window.EventSource = Events
    }, session)
    const now = new Date().toISOString()
    const conversation = { id: 21, type: 'direct', name: 'Linh Anh', otherUserId: 2,
      otherUsername: 'linhanh', memberCount: 2, lastMessage: 'hello', lastMessageAt: now,
      unreadCount: 0, online: true, createdAt: now }
    const messages = Object.entries(textById).map(([id,text]) => ({
      id:Number(id),conversationId:21,senderId:2,sender:'linhanh',
      senderDisplayName:'Linh Anh',text,createdAt:now,attachments:[],readByUserIds:[],
      reactions: Number(id) === 13 ? [{ emoji:'❤️', count:2, mine:false }] : [],
    }))
    messages.push({ id:14,conversationId:21,senderId:1,sender:'viewer',
      senderDisplayName:'Người xem',text:long101,translatedText:'Own translated output',
      translationLanguage:'en',createdAt:now,attachments:[],readByUserIds:[],
      reactions:[{ emoji:'👍', count:1, mine:true }] })
    messages.push({ id:15,conversationId:21,senderId:1,sender:'viewer',
      senderDisplayName:'Người xem',text:'tôi test dịch cái',
      translatedText:'আমি অনুবাদ পরীক্ষা করছি।',
      translationLanguage:'en',createdAt:now,attachments:[],readByUserIds:[] })
    messages.push({ id:16,conversationId:21,senderId:1,sender:'viewer',
      senderDisplayName:'Người xem',text:'không',createdAt:now,
      attachments:[],readByUserIds:[] })
    messages.push({ id:17,conversationId:21,senderId:2,sender:'linhanh',
      senderDisplayName:'Linh Anh',text:'không',createdAt:now,
      attachments:[],readByUserIds:[] })
    const requests = []
    await ctx.route(url => url.pathname.startsWith('/api/'), async route => {
      const req = route.request(), p = new URL(req.url()).pathname
      const json = (data, status=200) => route.fulfill({status, contentType:'application/json',
        headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*'},body:JSON.stringify(data)})
      if (req.method() === 'OPTIONS') return route.fulfill({status:204,
        headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,OPTIONS'}})
      if (p === '/api/translate') {
        const body = JSON.parse(req.postData() || '{}')
        requests.push(body.messageId)
        if (!autoTranslate && body.messageId === 17 && requests.filter(id => id === 17).length === 1) {
          return route.fulfill({status:502, contentType:'text/html', body:'upstream unavailable'})
        }
        await sleep(body.messageId === 17 ? 1900 : 650)
        return json({ translatedText: 'DỊCH ' + String(body.text).slice(0, 20) })
      }
      if (p === '/api/conversations') return json([conversation])
      if (p === '/api/conversations/memberships') return json({ids:[21],nextAfter:null})
      if (p === '/api/conversations/21/messages') return json(messages)
      if (p === '/api/conversation-categories') return json([])
      if (p === '/api/preferences/translation') return json({ targetLanguage:'en',autoTranslate })
      if (p === '/api/preferences') return json({targetLanguage:'en',autoTranslate,appLocale:'vi'})
      if (p === '/api/friends') return json([{id:2,username:'linhanh',displayName:'Linh Anh',online:true,status:'accepted',updatedAt:now}])
      if (p === '/api/push/config') return json({configured:false})
      return json([])
    })
    const page = await ctx.newPage()
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    await page.goto(origin + '/chat')
    await page.locator('.desktop-conversation-rail .desktop-conversation-rail-row button').first().click()
    const row = id => page.locator(`[data-message-id="${id}"]`)
    // Use the visible desktop toolbar; the legacy inline action is mobile-only.
    const translationAction = (id, name = 'Dịch tin nhắn') =>
      row(id).locator('.chat-message-hover-toolbar').getByRole('button', { name, exact: true })
    const clickTranslation = async (id, name) => {
      await row(id).locator('.bubble').hover()
      await translationAction(id, name).click()
    }
    const assertReactionAnchored = async (id, state) => {
      const bounds = await row(id).evaluate(message => {
        const bubble = message.querySelector('.bubble')?.getBoundingClientRect()
        const reactions = message.querySelector('.message-reactions')?.getBoundingClientRect()
        if (!bubble || !reactions) return null
        const hasReactions = Boolean(message.querySelector('.reaction-chip'))
        return {
          bottomGap: reactions.bottom - bubble.bottom,
          expectedGap: hasReactions ? 24 : 10,
          paddingBottom: parseFloat(getComputedStyle(message.querySelector('.bubble')).paddingBottom),
          hasReactions,
          sideGap: message.classList.contains('mine')
            ? reactions.right - bubble.right : reactions.left - bubble.left,
        }
      })
      assert.ok(bounds && Math.abs(bounds.bottomGap - bounds.expectedGap) <= 2 &&
        (!bounds.hasReactions || bounds.paddingBottom <= 10) &&
        Math.abs(bounds.sideGap) <= 2,
      `Reaction must follow its bubble without extra background padding (${state}, message ${id}): ${JSON.stringify(bounds)}`)
    }
    await row(11).locator('.bubble').waitFor({state:'visible'})
    if (autoTranslate) {
      await row(11).locator('.chat-translation-loading').waitFor({state:'visible'})
      await row(17).locator('.chat-translation-loading').waitFor({state:'visible'})
      const incomingDuringLoading = await row(17).locator('.bubble').boundingBox()
      assert.ok(incomingDuringLoading?.width < 120,
        'Loading must not stretch an incoming 5-character message bubble')
    } else {
      assert.equal(requests.length, 0, 'Do not translate automatically when disabled')
      assert.equal(await row(11).locator('.chat-translation-dual').count(), 0)
      await clickTranslation(11)
      await row(11).locator('.chat-translation-loading').waitFor({state:'visible'})
    }
    await row(11).locator('.chat-translation-dual').waitFor({state:'visible'})
    await assertReactionAnchored(11, 'incoming bilingual')
    const topText = await row(11).locator('.chat-translation-dual > .translation-flip-content').boundingBox()
    const originalText = await row(11).locator('.chat-translation-original').boundingBox()
    assert.ok(topText && originalText && topText.y + topText.height <= originalText.y,
      'Translation must be physically above the original message')
    assert.ok((await row(11).locator('.chat-translation-dual > .translation-flip-content').innerText()).startsWith('DỊCH'))
    assert.equal(await row(11).locator('.chat-translation-original').innerText(), short99)
    assert.ok(!(await row(11).locator('.bubble').innerText()).includes('Bản dịch:'))

    if (!autoTranslate) {
      await clickTranslation(12)
    }
    await row(12).locator('.chat-translation-dual').waitFor({state:'visible'})
    assert.equal(await row(12).locator('.chat-translation-original').innerText(), short100)
    if (!autoTranslate) {
      await clickTranslation(13)
      await row(13).locator('.chat-translation-loading').waitFor({state:'visible'})
    }
    await row(13).locator('.translation-flip-pill').waitFor({state:'visible'})
    await assertReactionAnchored(13, 'collapsed translated bubble')
    const longBubble = await row(13).locator('.bubble').boundingBox()
    const longToggle = await row(13).locator('.translation-flip-pill').boundingBox()
    assert.ok(longBubble && longToggle && longToggle.y >= longBubble.y + longBubble.height,
      'The original-text switch belongs below the long message')
    assert.equal(await row(13).locator('.chat-translation-original').count(),0, 'Long messages show one text at a time')
    assert.ok((await row(13).locator('.translation-flip-content').innerText()).startsWith('DỊCH'))
    await row(13).getByRole('button', {name:'Hiện tin nhắn gốc'}).click()
    assert.equal(await row(13).locator('.translation-flip-content').innerText(), long101)
    await assertReactionAnchored(13, 'expanded original')
    await row(13).getByRole('button', {name:'Hiện nội dung đã dịch'}).click()
    assert.ok((await row(13).locator('.translation-flip-content').innerText()).startsWith('DỊCH'))
    await assertReactionAnchored(13, 'collapsed again')
    // Own short bilingual text must stay compact and legible on its gradient.
    if (!autoTranslate) {
      await clickTranslation(15)
    }
    await row(15).locator('.chat-translation-dual').waitFor({state:'visible'})
    await assertReactionAnchored(15, 'sent bilingual')
    const ownBubble = row(15).locator('.chat-translation-dual')
    const ownBox = await ownBubble.boundingBox()
    assert.ok(ownBox?.width < 290, 'Short sent bilingual messages must shrink-wrap their text')
    const colors = await row(15).evaluate(el => {
      const bubble = el.querySelector('.chat-translation-dual')
      const original = el.querySelector('.chat-translation-original')
      return {
        text: getComputedStyle(original).color,
        divider: getComputedStyle(original).borderTopColor,
        background: getComputedStyle(bubble).backgroundImage,
      }
    })
    assert.equal(colors.text, 'rgb(244, 247, 255)', 'Own original text must use near-white contrast')
    assert.ok(colors.divider.startsWith('rgba(255, 255, 255,'),
      'Own translation divider must contrast against the gradient')
    assert.ok(colors.background.includes('rgb(29, 78, 216)'),
      'Own bubble must use the stronger blue-to-purple gradient')

    if (autoTranslate) {
      await row(14).locator('.translation-flip-pill').waitFor({state:'visible'})
      assert.equal(await row(14).locator('.translation-flip-content').innerText(), 'Own translated output')
      await row(14).getByRole('button', {name:'Hiện tin nhắn gốc'}).click()
      assert.equal(await row(14).locator('.translation-flip-content').innerText(), long101)
      assert.deepEqual([...requests].sort((a,b)=>a-b), [11,12,13,17],
        'Automatic translation must not re-request already translated outgoing messages')
    } else {
      await clickTranslation(11, 'Ẩn dịch')
      assert.equal(await row(11).locator('.chat-translation-dual').count(),0, 'Manual translation can be hidden')
      await row(11).locator('.bubble').hover()
      assert.equal(await translationAction(11).count(), 1)
      await clickTranslation(14)
      await row(14).locator('.translation-flip-pill').waitFor({state:'visible'})
      assert.equal(await row(14).locator('.translation-flip-content').innerText(), 'Own translated output')
      const originalBefore = await row(16).locator('.bubble').boundingBox()
      await clickTranslation(16)
      await row(16).locator('.chat-translation-loading').waitFor({state:'visible'})
      const originalDuring = await row(16).locator('.bubble').boundingBox()
      assert.ok(originalBefore && originalDuring &&
        Math.abs(originalBefore.width - originalDuring.width) < 2 &&
        Math.abs(originalBefore.x + originalBefore.width -
                 originalDuring.x - originalDuring.width) < 2,
        'Loading must not stretch or shift a short sent message bubble')
      await row(16).locator('.chat-translation-dual').waitFor({state:'visible'})
      const shortTranslated = await row(16).locator('.chat-translation-dual').boundingBox()
      assert.ok(shortTranslated?.width < 220, 'Short bilingual message must not stretch to panel width')
      assert.equal(requests.length,4, 'Manual toggle must reuse existing translations')
      // A non-JSON cloud proxy error should produce a useful status and keep retry available.
      await clickTranslation(17)
      await row(17).locator('.bubble').hover()
      await translationAction(17, 'Thử dịch lại').waitFor({state:'visible'})
      await page.getByText('Dịch vụ AI hoặc backend không phản hồi (HTTP 502)', {exact:false}).waitFor({state:'visible'})
      await clickTranslation(17, 'Thử dịch lại')
      await row(17).locator('.chat-translation-dual').waitFor({state:'visible'})
      assert.equal(requests.filter(id => id === 17).length, 2,
        'Manual translation retry must issue a second request after upstream failure')
    }
    await page.setViewportSize({ width:390, height:844 })
    await assertReactionAnchored(13, 'mobile incoming')
    await assertReactionAnchored(15, 'mobile sent')
    assert.deepEqual(errors, [], 'No uncaught browser exceptions')
    await ctx.close()
    console.log(`PASS ${autoTranslate ? 'automatic' : 'manual'}: loading, 99/100/101 characters, order and toggle`)
  }
} finally {
  await browser?.close()
  vite.kill()
}