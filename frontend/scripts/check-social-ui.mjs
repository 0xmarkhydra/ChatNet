import { chromium } from 'playwright'
import { spawn } from 'node:child_process'
import { createServer } from 'node:net'
import { mkdirSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { setTimeout as delay } from 'node:timers/promises'

const port = await new Promise((done, reject) => {
  const s = createServer()
  s.once('error', reject)
  s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => done(p)) })
})
const origin = `http://127.0.0.1:${port}`
const frontendRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const server = spawn(process.execPath, ['node_modules/vite/bin/vite.js', '--host', '127.0.0.1',
  '--port', String(port), '--strictPort'], { cwd: frontendRoot, stdio: ['ignore', 'pipe', 'pipe'], env: { ...process.env, VITE_API_URL: 'http://localhost:8080' } })
let serverLog = ''
server.stdout.on('data', data => { serverLog += data.toString() })
server.stderr.on('data', data => { serverLog += data.toString() })
let browser
const assert = (condition, message) => { if (!condition) throw new Error(message) }
const conversations = [
  { id: 1, name: 'Minh Anh', type: 'direct', otherUserId: 2, otherUsername: 'minhanh', memberCount: 2, unreadCount: 1, lastMessage: 'Xin chào', online: true,
    createdAt: '2026-10-02T07:00:00Z', lastMessageAt: '2026-10-02T07:00:00Z' },
  { id: 3, name: 'Nhóm Sovo', type: 'group', memberCount: 5, unreadCount: 0, lastMessage: 'Đang làm giao diện',
    online: false, createdAt: '2026-10-02T07:00:00Z', lastMessageAt: '2026-10-02T07:00:00Z' },
]
const session = {
  token: 'mock.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
  refreshToken: 'm'.repeat(43), sessionId: 'app-layout-smoke',
  user: { id: 1, username: 'soco_user', displayName: 'Sovo Tester', email: 'test@example.com' },
}
const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'Authorization, Content-Type', 'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS' }
const portraitImageUrl = 'data:image/svg+xml,' + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="360" height="900" viewBox="0 0 360 900"><rect width="360" height="900" fill="#f3f6fa"/><rect x="0" y="0" width="65" height="65" fill="#f24"/><rect x="295" y="0" width="65" height="65" fill="#2ac"/><rect x="0" y="835" width="65" height="65" fill="#4a2"/><rect x="295" y="835" width="65" height="65" fill="#f90"/></svg>')
let storedProfile = { username: 'soco_user', displayName: 'Sovo Tester', bio: '', city: '', avatarSet: false, coverSet: false, updatedAt: '2026-11-05T09:00:00Z' }
let profileUpdatePayload = null
let storedPrivacy = { searchableByUsername: true, searchableByName: true, searchableByEmail: false, allowFriendRequests: true, showOnlineStatus: true }
const fixturePost = {
  id: 88, author: 'minhanh', authorDisplayName: 'Minh Anh',
  content: 'Câu chuyện đẹp tại Đà Lạt #DuLichVietNam #SocCoMoments',
  likes: 12, liked: false, saved: false, comments: [], visibility: 'public',
  attachments: [{ storageRef: 'test/feed.jpg', name: 'Đà Lạt', sizeBytes: 104093,
    contentType: 'image/jpeg', kind: 'image', url: origin + '/default-profile-cover.jpg' }],
  createdAt: '2026-11-05T06:30:00Z',
}
const feedPosts = [fixturePost]
let lastCommentPayload = null
let commentRequests = 0
const suggestions = [{id: 4, username:'phuonglinh', displayName:'Phương Linh', online:true}]
let followingRequests = 0
let savedRequests = 0
let savedDelay = 0
let lastFeedCreated = null
let composerCreateAttempts = 0
let composerCreateDelay = 0
let composerRejectNextCreate = false
let lastFeedEdited = null
let mentionReadCalls = 0
let incomingMention = { id: 401, postId: 88, author: 'minhanh', authorDisplayName: 'Minh Anh',
  createdAt: '2026-11-11T08:00:00Z', readAt: null }
let rejectNextEdit = false
let createdFeedPost = null
let lastStoryCreated = null
let createdTextStory = null
let rejectNextTextStory = false
let presignedUploads = 0
let friendRequestsSent = 0
let rejectStoryDirect = false
const storyReplyRequests = []
const repostOnly = process.argv.includes('--repost-only')
const postShareMessages = []
const mediaOnly = process.argv.includes('--media-only')
const headerOnly = process.argv.includes('--header-only')
const postHeaderOnly = process.argv.includes('--post-header-only')
const commentsOnly = process.argv.includes('--comments-only')
const storyTextOnly = process.argv.includes('--story-text-only')
const postPreviewOnly = process.argv.includes('--post-preview-only')
const postProfileOnly = process.argv.includes('--socco-67-only')
let genericPreviewRequests = 0


try {
  let ready = false
  for (let i=0; i<60; i++) {
    if (server.exitCode !== null) throw new Error('Vite exited: ' + serverLog)
    try { if ((await fetch(origin)).ok) { ready = true; break } } catch {}
    await delay(200)
  }
  assert(ready, 'Vite did not start: ' + serverLog)
  for (const channel of [undefined, 'msedge', 'chrome']) {
    try {
      browser = await chromium.launch({ headless: true, channel })
      break
    } catch (error) {
      if (!/doesn't exist|not found/.test(String(error)) || channel === 'chrome') throw error
    }
  }
  // This suite uses Vietnamese accessible names. The auto preference must resolve consistently across hosts.
  const page = await browser.newPage({ viewport: { width: 1586, height: 992 }, locale: 'vi-VN' })
  // A cold Vite cache compiles for longer than the 30 s default on slow machines.
  page.setDefaultNavigationTimeout(120_000)
  if (process.argv.includes('--smart-composer-only')) {
    await page.context().grantPermissions(['geolocation'], { origin })
    await page.context().setGeolocation({ latitude: 21.03, longitude: 105.85, accuracy: 5 })
    await page.route('https://api.bigdatacloud.net/data/reverse-geocode-client?**', route => route.fulfill({ json: { city: 'Hà Nội', countryName: 'Việt Nam' }, headers: cors }))
  }
  const errors = []
  page.on('pageerror', err => errors.push(err.message))
  if (postPreviewOnly) page.on('console', message => {
    if (message.type() === 'error') console.error(message.text().slice(0, 1200))
  })
  await page.addInitScript(value => localStorage.setItem('chatnet-session', JSON.stringify(value)), session)
  if (postPreviewOnly) {
    await page.addInitScript(() => {
      window.EventSource = class extends EventTarget { close() {} }
    })
  }
  await page.route('**/mock-upload**', route => route.fulfill({ status: 200, headers: cors, body: '' }))
  await page.route(url => url.pathname.startsWith('/api/'), async route => {
    const req = route.request(), path = new URL(req.url()).pathname
    const json = body => route.fulfill({ status: 200, contentType: 'application/json', headers: cors, body: JSON.stringify(body) })
    if (req.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors })
    if (path === '/api/events') return route.fulfill({ status: 200, contentType: 'text/event-stream', headers: cors, body: ': connected\n\n' })
    if (postPreviewOnly && path === '/api/conversations/1/messages' && req.method() === 'GET') {
      return json(['/feed?tab=feed&post=88', '/feed/posts/88', '/feed/posts/999'].map((link, index) => ({
        id: 20 + index, conversationId: 1, senderId: 2, sender: 'minhanh',
        text: 'https://chat.codelocal.cloud' + link, attachments: [],
        createdAt: '2026-11-06T08:00:00Z', readByUserIds: [],
      })))
    }
    if (postPreviewOnly && path === '/api/posts/999') return route.fulfill({ status: 404, headers: cors })
    if (postPreviewOnly && path === '/api/conversations/memberships') return json({ ids: [1, 3], nextAfter: null })
    if (postPreviewOnly && path === '/api/link-preview') {
      genericPreviewRequests++
      return json({ url: origin, domain: 'chat.codelocal.cloud', title: 'Generic site banner' })
    }
    if (path === '/api/feed/moderation/reports') return route.fulfill({ status: 403, contentType: 'application/json', headers: cors, body: JSON.stringify({error: 'forbidden'}) })
    if (path === '/api/conversations/direct' && req.method() === 'POST') {
      if (req.postDataJSON().username !== 'minhanh') return json({})
      if (rejectStoryDirect) return route.fulfill({
        status: 403, contentType: 'application/json', headers: cors,
        body: JSON.stringify({ error: 'Không thể mở cuộc trò chuyện' }),
      })
      return json(conversations[0])
    }
    if ((repostOnly || process.argv.includes('--story-reply-only')) && path.endsWith('/e2ee/status')) return json({ mode: 'legacy' })
    if (repostOnly && /^\/api\/conversations\/(1|3)\/messages$/.test(path) && req.method() === 'POST') {
      postShareMessages.push({ path, ...req.postDataJSON() })
      return json({ id: 804, text: req.postDataJSON().text })
    }
    if (path === '/api/conversations/1/messages' && req.method() === 'POST') {
      const body = req.postDataJSON()
      storyReplyRequests.push(body)
      return json({
        id: 250 + storyReplyRequests.length, clientId: body.clientId,
        conversationId: 1, senderId: 1, sender: 'soco_user',
        text: body.text, attachments: body.attachments || [],
        ...(body.replyToStoryId ? { replyToStoryId: body.replyToStoryId } : {}),
        createdAt: new Date().toISOString(),
      })
    }
    if (mediaOnly && path === '/api/conversations/1/messages' && req.method() === 'GET') return json([{
      id: 12, conversationId: 1, senderId: 2, sender: 'minhanh',
      senderDisplayName: 'Minh Anh', text: '',
      attachments: [
        { kind: 'image', storageRef: 'test/chat-photo-1', name: 'Ảnh hội thoại 1',
          sizeBytes: 300, contentType: 'image/jpeg', url: origin + '/default-profile-cover.jpg' },
        { kind: 'image', storageRef: 'test/chat-photo-2', name: 'Ảnh hội thoại 2',
          sizeBytes: 300, contentType: 'image/svg+xml', url: portraitImageUrl },
      ],
      createdAt: '2026-11-06T08:00:00Z', readByUserIds: [],
    }])
    if (mediaOnly && path === '/api/conversations/1/shared' && new URL(req.url()).searchParams.get('kind') === 'media') return json({
      items: [{
        id: 12, sender: 'minhanh', senderDisplayName: 'Minh Anh',
        text: '', createdAt: '2026-11-06T08:00:00Z',
        attachments: [
          { kind: 'image', storageRef: 'test/chat-photo-1', name: 'Ảnh đã chia sẻ 1', sizeBytes: 300,
            contentType: 'image/jpeg', url: origin + '/default-profile-cover.jpg' },
          { kind: 'image', storageRef: 'test/chat-photo-2', name: 'Ảnh đã chia sẻ 2', sizeBytes: 300,
            contentType: 'image/svg+xml', url: portraitImageUrl },
        ],
      }], nextBefore: null,
    })
    if ((mediaOnly || postPreviewOnly) && /\/api\/conversations\/\d+\/pins$/.test(path)) return json([])
    if (path === '/api/conversations') return json(conversations)
    if (path === '/api/conversation-categories') return json([])
    if (path.endsWith('/messages')) return json([])
    if (path.endsWith('/members')) return json([{ id: 1, username: 'soco_user', displayName: 'Sovo Tester', role: 'owner', online: true }])
    if (path.endsWith('/group-settings')) return json({ requireApproval: false, adminCanInvite: true, adminCanApprove: true, adminCanEditInfo: true })
    if (/\/(invites|join-requests|admin-audit)$/.test(path)) return json([])
    if (path === '/api/friends') return json((process.argv.includes('--smart-composer-only') || process.argv.includes('--legacy-smart-composer-only')) ? [
      { id: 24, username: 'minhanh', displayName: 'Minh Anh', online: true, status: 'accepted', updatedAt: '2026-11-01T00:00:00Z' },
      { id: 25, username: 'anhthu', displayName: 'Anh Thư', online: false, status: 'accepted', updatedAt: '2026-11-01T00:00:00Z' },
    ] : [])
    if (path === '/api/friends/requests') return json([])
    if (path === '/api/users/minhanh/profile') return json({
      id: 2, username: 'minhanh', displayName: 'Minh Anh',
      avatarSet: false, coverSet: false, allowFriendRequests: true,
      updatedAt: '2026-11-05T00:00:00Z',
    })
    if (postProfileOnly && path === '/api/users/phuonglinh/profile') return json({
      ...suggestions[0], avatarSet: false, coverSet: false,
    })
    if (path === '/api/users/suggestions') return json(suggestions)
    if (path === '/api/users/search') return json([])
    if (path === '/api/friends/4' && req.method() === 'POST') { friendRequestsSent++; return json({ ...suggestions[0], status:'pending', direction:'outgoing', updatedAt:new Date().toISOString() }) }
    if (path === '/api/feed/mentions' && req.method() === 'GET') return json([incomingMention])
    if (path === '/api/feed/mentions/401/read' && req.method() === 'POST') {
      mentionReadCalls++
      incomingMention = { ...incomingMention, readAt: new Date().toISOString() }
      return route.fulfill({ status: 204, headers: cors })
    }
    if (repostOnly && path === '/api/posts/88/repost') {
      if (req.method() === 'DELETE') {
        const at = feedPosts.findIndex(post => post.id === fixturePost.myRepostId)
        if (at >= 0) feedPosts.splice(at, 1)
        delete fixturePost.myRepostId
        fixturePost.repostCount = Math.max(0, fixturePost.repostCount - 1)
        return route.fulfill({ status: 204, headers: cors })
      }
      if (req.method() === 'POST') {
        const { kind, content } = req.postDataJSON()
        const id = kind === 'quick' ? 89 : 90
        const originalPost = { ...fixturePost }
        feedPosts.unshift({
          id, author: 'soco_user', authorDisplayName: 'Sovo Tester', content, likes: 0, liked: false,
          comments: [], visibility: 'public', createdAt: new Date().toISOString(), repostKind: kind, originalPost,
        })
        if (kind === 'quick') fixturePost.myRepostId = id
        fixturePost.repostCount = (fixturePost.repostCount || 0) + 1
        return json({ ...fixturePost })
      }
    }
    if (path === '/api/posts/88' && req.method() === 'GET') return json({ ...fixturePost })
    if (path === '/api/posts/88/reactions' && req.method() === 'POST') {
      const selected = req.postDataJSON().emoji
      fixturePost.myReaction = fixturePost.myReaction === selected ? '' : selected
      fixturePost.liked = Boolean(fixturePost.myReaction)
      fixturePost.likes += fixturePost.liked ? 1 : -1
      return json({ ...fixturePost })
    }
    if (path === '/api/posts/88/save' && req.method() === 'POST') { fixturePost.saved = !fixturePost.saved; return json({ ...fixturePost }) }
    if (path === '/api/posts/88/comments' && req.method() === 'GET') {
      const root = Number(new URL(req.url()).searchParams.get('root'))
      const roots = fixturePost.comments.filter(comment => !comment.parentId)
      return json({
        items: root ? fixturePost.comments.filter(comment => comment.parentId === root) : roots,
        totalCount: fixturePost.comments.length,
        rootCount: roots.length,
        hasMore: false,
      })
    }
    if (path === '/api/posts/88/comments' && req.method() === 'POST') {
      lastCommentPayload = req.postDataJSON()
      commentRequests++
      fixturePost.comments = [...fixturePost.comments, {
        id: 500 + commentRequests, author: 'soco_user', authorDisplayName: 'Sovo Tester',
        content: lastCommentPayload.content, parentId: lastCommentPayload.parentId ?? null,
        createdAt: new Date().toISOString(),
      }]
      return json({ ...fixturePost })
    }
    if (path === '/api/posts/101' && req.method() === 'PATCH') {
      lastFeedEdited = req.postDataJSON()
      if (rejectNextEdit) {
        rejectNextEdit = false
        return route.fulfill({ status: 500, contentType: 'application/json',
          headers: cors, body: JSON.stringify({ error: 'Không lưu được bài thử nghiệm' }) })
      }
      createdFeedPost = { ...createdFeedPost, ...lastFeedEdited, updatedAt: new Date().toISOString() }
      return json(createdFeedPost)
    }
    if (path === '/api/feed/topics') return json([])
    if (path === '/api/feed/places/vn-01/save') return json({ok:true})
    if (path === '/api/feed/places/vn-01/posts') return json({items:[
      {id:971,author:'an',authorDisplayName:'An',content:'Place fixture',placeName:'Hà Nội',topics:['Du lịch'],createdAt:'2026-10-02T00:00:00Z'},
    ],hasMore:false})
    if (path === '/api/feed/places') return json([
      {id:'vn-01',name:'Hà Nội',province:'Hà Nội',provinceCode:'01',kind:'province',source:'HDX-VNM',latitude:20.97,longitude:105.65,saved:false},
    ])
    if (path === '/api/posts') {
      const params = new URL(req.url()).searchParams
      if (req.method() === 'POST') {
        lastFeedCreated = req.postDataJSON()
        composerCreateAttempts++
        if (composerCreateDelay) await delay(composerCreateDelay)
        if (composerRejectNextCreate) {
          composerRejectNextCreate = false
          return route.fulfill({ status: 422, contentType: 'application/json', headers: cors, body: JSON.stringify({ error: 'Không đăng được bài thử nghiệm' }) })
        }
        createdFeedPost = { id: 101, author: 'soco_user', authorDisplayName: 'Sovo Tester',
          content: lastFeedCreated.content, likes: 0, liked: false, saved: false, comments: [],
          attachments: [], visibility: lastFeedCreated.visibility || 'public',
          background: lastFeedCreated.background || '',
          createdAt: new Date().toISOString() }
        return json(createdFeedPost)
      }
      if (params.get('ranked') === '1') return json({ posts: feedPosts })
      if (params.get('scope') === 'following') { followingRequests++; return json(feedPosts) }
      if (params.get('scope') === 'saved') {
        savedRequests++
        const respond = () => json(feedPosts.filter(post => post.saved))
        return savedDelay ? new Promise(resolve => setTimeout(resolve, savedDelay)).then(respond) : respond()
      }
      if (params.get('q')) return json(feedPosts.filter(post=>post.content.toLowerCase().includes(params.get('q').toLowerCase())))
      if (params.get('author') === 'minhanh') return json(feedPosts)
      if (params.get('scope') === 'mine') return json([{
        id: 91, author: 'soco_user', authorDisplayName: 'Sovo Tester',
        content: 'Bài viết kiểm thử giao diện trang cá nhân',
        likes: 3, liked: false, comments: [], visibility: 'public',
        attachments: [{
          storageRef: 'test/profile.jpg', name: 'Ảnh kiểm thử', sizeBytes: 104093,
          contentType: 'image/jpeg', kind: 'image', url: origin + '/default-profile-cover.jpg',
        }],
        createdAt: '2026-11-05T07:00:00Z',
      }])
      return json(feedPosts)
    }
    if (path === '/api/media/presign' && req.method() === 'POST') {
      const input = req.postDataJSON()
      presignedUploads++
      return json({ uploadUrl: origin + '/mock-upload/' + presignedUploads,
        storageRef: input.scope + '/1/' + presignedUploads, key: 'mock-' + presignedUploads,
        expiresAt: '2099-01-01T00:00:00Z', kind: input.contentType.startsWith('video/') ? 'video' : 'image',
        downloadUrl: origin + '/default-profile-cover.jpg' })
    }
    if (path === '/api/stories' && req.method() === 'POST') {
      lastStoryCreated = req.postDataJSON()
      const details = { author: 'soco_user', authorDisplayName: 'Sovo Tester',
        createdAt: new Date().toISOString(), expiresAt: new Date(Date.now() + 86400000).toISOString() }
      if (lastStoryCreated.text) {
        if (rejectNextTextStory) {
          rejectNextTextStory = false
          return route.fulfill({ status: 500, contentType: 'application/json', headers: cors, body: '{"error":"cannot create story"}' })
        }
        createdTextStory = { ...details, id: 102, ...lastStoryCreated }
        return json(createdTextStory)
      }
      return json({ ...details, id: 101,
        attachment: { ...lastStoryCreated.attachment, url: origin + '/default-profile-cover.jpg' } })
    }
    if (postProfileOnly && path === '/api/stories/highlights' && req.method() === 'GET') return json([])
    if (path === '/api/stories') return json([
      ...(createdTextStory && new URL(req.url()).searchParams.get('includeText') === 'true' ? [createdTextStory] : []), {
      id: 29, author: 'minhanh', authorDisplayName: 'Minh Anh',
      attachment: { storageRef: 'test/story.jpg', kind: 'image', name: 'Tin mới', sizeBytes: 104093,
        contentType: 'image/jpeg', url: origin + '/default-profile-cover.jpg' },
      createdAt: '2026-11-05T08:00:00Z', expiresAt: '2099-01-01T00:00:00Z',
    }])
    if (path === '/api/calls') return json([])
    if (path === '/api/profile') {
      if (req.method() === 'PUT') {
        profileUpdatePayload = req.postDataJSON()
        storedProfile = { ...storedProfile, ...profileUpdatePayload, updatedAt: new Date().toISOString() }
        return json({ ...storedProfile, token: session.token })
      }
      return json(storedProfile)
    }
    if (path === '/api/privacy') {
      if (req.method() === 'PUT') storedPrivacy = { ...storedPrivacy, ...req.postDataJSON() }
      return json(storedPrivacy)
    }
    if (path === '/api/preferences' || path === '/api/preferences/translation') return json({ autoTranslate: true, targetLanguage: 'en', appLocale: postProfileOnly || commentsOnly || storyTextOnly || process.argv.includes('--story-reply-only') || process.argv.includes('--smart-composer-only') || process.argv.includes('--mobile-post-composer-only') ? 'vi' : 'auto' })
    if (path === '/api/i18n/bundle') return json({ locale: 'vi', version: 'mock', messages: {}, cache: 'hit' })
    if (path === '/api/users/nearby') return json({ users: [], expiresAt: new Date().toISOString() })
    return json({})
  })
  if (process.argv.includes('--community-only')) {
    const { checkCommunity } = await import('./check-community-board.mjs')
    await checkCommunity({ page, origin, fixturePost, errors })
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--story-reply-only')) {
    await page.goto(origin + '/feed', { waitUntil: 'domcontentloaded' })
    await page.getByRole('button', { name: 'Xem Story của Minh Anh' }).first().click()
    const storyDialog = page.locator('[data-slot="story-viewer"]')
    await storyDialog.waitFor({ state: 'visible' })
    const input = storyDialog.getByRole('textbox', { name: 'Trả lời Story của Minh Anh' })
    await input.fill('đẹp vậy')
    await input.focus()
    const focusStyle = await input.evaluate(element => ({
      outline: getComputedStyle(element).outlineStyle,
      shadow: getComputedStyle(element).boxShadow,
      borders: ['Top', 'Right', 'Bottom', 'Left'].map(side => getComputedStyle(element)['border' + side + 'Width']),
    }))
    // The shared keyboard focus outline is intentional; only asymmetric input borders are a regression.
    assert(focusStyle.borders.every(width => width === focusStyle.borders[0]),
      'Story composer should not show a vertical input divider: ' + JSON.stringify(focusStyle))
    rejectStoryDirect = true
    const failedDirect = page.waitForResponse(response => response.url().includes('/api/conversations/direct') && response.request().method() === 'POST')
    await storyDialog.getByRole('button', { name: 'Trả lời Story', exact: true }).click()
    assert((await failedDirect).status() === 403, 'Test must cover failed direct lookup')
    await page.waitForFunction(() => !document.querySelector('[data-slot="story-reply-composer"] button[type="submit"]')?.disabled)
    assert(await input.inputValue() === 'đẹp vậy' && await storyDialog.isVisible(),
      'Failed story reply must preserve draft and viewer')
    assert(storyReplyRequests.length === 0, 'Failed lookup must not send message')
    rejectStoryDirect = false
    const directResponse = page.waitForResponse(response => response.url().includes('/api/conversations/direct') && response.request().method() === 'POST' && response.status() === 200)
    const sendResponse = page.waitForResponse(response => response.url().includes('/api/conversations/1/messages') && response.request().method() === 'POST')
    await storyDialog.getByRole('button', { name: 'Trả lời Story', exact: true }).click()
    await directResponse
    assert((await sendResponse).ok(), 'Story reply should receive a successful chat send receipt')
    await page.waitForFunction(() => document.querySelector('[data-slot="story-viewer"] input')?.value === '')
    assert(await storyDialog.isVisible(), 'Successful Story reply must keep viewer open')
    assert(storyReplyRequests.length === 1
      && storyReplyRequests[0].text.includes('đẹp vậy')
      && (storyReplyRequests[0].text.startsWith('↪️ Trả lời Story') || Number.isSafeInteger(storyReplyRequests[0].replyToStoryId))
      && typeof storyReplyRequests[0].clientId === 'string',
      'Reply Story must send a single contextual message using chat outbox: ' + JSON.stringify(storyReplyRequests))
    assert(errors.length === 0, 'Story reply browser errors: ' + JSON.stringify(errors))
    console.log('Story reply PASS: no focus divider; failed lookup keeps draft; single chat message with Story context')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--feed-filter-scroll-only')) {
    feedPosts.push(...Array.from({ length: 4 }, (_, i) => ({ ...fixturePost, id: 900 + i })))
    savedDelay = 800
    const warmed = page.waitForResponse(response => new URL(response.url()).searchParams.get('scope') === 'saved')
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto(origin + '/feed?feed=all', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const feed = page.locator('.feed-view.social-feed')
    const filters = feed.getByRole('group', { name: 'Lọc bảng tin' })
    const latest = filters.getByRole('button', { name: 'Mới nhất', exact: true })
    const saved = filters.getByRole('button', { name: 'Đã lưu', exact: true })
    await feed.locator('.feed-post-card').first().waitFor()
    const previous = await feed.evaluate(el => { el.scrollTop = 120; return el.scrollTop })
    assert(previous >= 100, 'Fixture needs enough scroll distance to catch a reset')
    await warmed
    await saved.click()
    await feed.getByText('Chưa có bài viết đã lưu', { exact: true }).waitFor()
    assert(await saved.getAttribute('aria-pressed') === 'true', 'Saved tab should be selected')
    const savedTop = await feed.evaluate(el => el.scrollTop)
    assert(Math.abs(savedTop - previous) <= 1, 'Saved empty state reset the feed from ' + previous + ' to ' + savedTop)
    await latest.click()
    await feed.locator('.feed-post-card').first().waitFor()
    assert(await latest.getAttribute('aria-pressed') === 'true', 'Latest tab should be selected again')
    const latestTop = await feed.evaluate(el => el.scrollTop)
    assert(Math.abs(latestTop - previous) <= 1, 'Latest tab reset the feed from ' + previous + ' to ' + latestTop)
    await saved.click()
    await feed.getByText('Chưa có bài viết đã lưu', { exact: true }).waitFor()
    assert(savedRequests === 1, 'First Saved page should be warmed once and reused across filter changes')
    console.log('PASS: one background Saved request despite 800 ms latency and repeated switches')
    console.log('PASS: mobile feed scroll across Latest → empty Saved → Latest (' + previous + ' → ' + savedTop + ' → ' + latestTop + ' px)')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  if (repostOnly) {
    await page.goto(origin + '/feed', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const toolbar = page.locator('.feed-post-card .feed-post-toolbar').first()
    await toolbar.getByRole('button', { name: 'Chia sẻ bài viết' }).click()
    await page.getByRole('button', { name: 'Đăng lại ngay' }).click()
    const sourceLink = page.getByRole('button', { name: 'Mở bài viết gốc của Minh Anh' })
    await sourceLink.waitFor()
    assert(await page.locator('.feed-post-card').count() === 1, 'Quick repost must not duplicate its original in the feed')
    await sourceLink.click()
    const details = page.getByRole('dialog', { name: 'Bài viết của Minh Anh' })
    await details.getByRole('button', { name: 'Chia sẻ bài viết' }).click()
    await page.getByRole('button', { name: 'Bỏ đăng lại', exact: true }).click()
    await details.getByRole('button', { name: 'Chia sẻ bài viết' }).click()
    await page.getByRole('button', { name: 'Gửi qua chat' }).click()
    const receiver = page.getByRole('dialog', { name: 'Gửi bài viết qua chat' })
    await receiver.getByRole('button', { name: 'Minh Anh' }).click()
    assert(postShareMessages.length === 0, 'Selecting a chat must not send a message')
    await receiver.getByRole('button', { name: 'Gửi', exact: true }).click()
    await receiver.waitFor({ state: 'detached' })
    assert(postShareMessages[0]?.path === '/api/conversations/1/messages' &&
      postShareMessages[0]?.text === origin + '/feed/posts/88?ref=share' &&
      postShareMessages[0]?.attachments?.length === 0, 'Direct chat receives only the original link')
    await details.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
    await page.setViewportSize({ width: 390, height: 720 })
    await toolbar.getByRole('button', { name: 'Chia sẻ bài viết' }).click()
    await page.getByRole('button', { name: 'Đăng lại kèm lời', exact: true }).click()
    const quote = page.getByRole('dialog', { name: 'Đăng lại kèm lời' })
    const bounds = await quote.boundingBox()
    assert(bounds && bounds.x >= 0 && bounds.x + bounds.width <= 390, 'Quote composer must fit mobile viewport')
    await quote.getByLabel('Ý kiến của bạn').fill('Góc nhìn của tôi về bài viết')
    await quote.getByRole('button', { name: 'Đăng bài trích dẫn' }).click()
    const quoteCard = page.locator('.feed-post-card').filter({ hasText: 'Góc nhìn của tôi về bài viết' })
    await quoteCard.getByRole('button', { name: 'Mở bài viết gốc của Minh Anh' }).waitFor()
    await quoteCard.getByRole('button', { name: 'Chia sẻ bài viết' }).click()
    await page.getByRole('button', { name: 'Gửi qua chat' }).click()
    const pickerBounds = await receiver.boundingBox()
    assert(pickerBounds && pickerBounds.x >= 0 && pickerBounds.x + pickerBounds.width <= 390, 'Chat picker fits mobile viewport')
    await receiver.getByRole('button', { name: 'Nhóm Sovo' }).click()
    await receiver.getByRole('button', { name: 'Gửi', exact: true }).click()
    await receiver.waitFor({ state: 'detached' })
    assert(postShareMessages[1]?.path === '/api/conversations/3/messages' &&
      postShareMessages[1]?.text === origin + '/feed/posts/90?ref=share', 'Group chat receives the quote permalink')
    assert(errors.length === 0, 'Unexpected browser errors: ' + errors.join(', '))
    console.log('PASS: unified share menu, desktop repost and undo, mobile quotes, and direct/group chat link delivery')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (postProfileOnly) {
    fixturePost.comments = [
      { id: 501, author: 'phuonglinh', authorDisplayName: 'Phương Linh', content: 'Bình luận thử', createdAt: fixturePost.createdAt, replyCount: 1, threadReplyCount: 1 },
      { id: 502, parentId: 501, author: 'soco_user', authorDisplayName: 'Sovo Tester', content: 'Phản hồi thử', createdAt: fixturePost.createdAt },
    ]
    const feedURL = origin + '/?sort=latest'
    const card = page.locator('article[data-post-id="88"]')
    const details = page.locator('[data-slot="post-detail-header"], dialog.post-comments-page')
    const profile = page.locator('.visitor-profile')
    async function expectVisitor(username, displayName) {
      await page.waitForURL(origin + '/' + username)
      await details.waitFor({ state: 'detached' })
      await profile.getByText(displayName, { exact: true }).first().waitFor()
    }

    await page.goto(feedURL)
    await card.locator('.post-thread-date, .feed-post-open-date').first().press('Enter')
    await details.first().waitFor()
    await page.locator('.post-comments-author-name').getByText('Minh Anh', { exact: true }).click()
    await expectVisitor('minhanh', 'Minh Anh')
    await profile.locator('#visitor-profile-tab-image').click()
    await profile.locator('.visitor-media-grid img').first().waitFor()
    await profile.locator('#visitor-profile-tab-posts').click()
    await profile.locator('article[data-post-id="88"]').waitFor()
    await page.goBack()
    await page.waitForURL(feedURL)
    assert(await details.count() === 0, 'Browser Back should not reopen dismissed post details')

    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto(origin + '/feed/posts/88?ref=share&sort=latest')
    await details.first().waitFor()
    await page.getByRole('button', { name: 'Phương Linh', exact: true }).first().click()
    await expectVisitor('phuonglinh', 'Phương Linh')
    await page.goBack()
    await page.waitForURL(feedURL)
    assert(await details.count() === 0, 'Returning from profile should remove the shared post route')

    await page.goto(origin + '/feed?tab=feed&post=88&sort=latest')
    await details.first().waitFor()
    await page.getByRole('button', { name: 'Trả lời Phương Linh', exact: true }).click()
    await page.getByRole('button', { name: 'Sovo Tester', exact: true }).first().press('Enter')
    await page.waitForURL(origin + '/soco_user')
    await details.waitFor({ state: 'detached' })
    await page.goBack()
    await page.waitForURL(feedURL)
    assert(await details.count() === 0, 'Browser Back should not reopen a legacy post link')
    await card.locator('.post-thread-date, .feed-post-open-date').first().click()
    await details.first().waitFor()
    await page.getByRole('button', { name: 'Phương Linh', exact: true }).first().click()
    await expectVisitor('phuonglinh', 'Phương Linh')
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('Profile route smoke PASS: author, commenter, own profile, desktop media, mobile, Back, shared and legacy links')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--post-detail-dock-only')) {
    await page.goto(origin + '/feed', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const post = page.locator('.feed-post-card').first()
    await post.getByRole('button', { name: 'Mở bài viết' }).press('Enter')
    const details = page.getByRole('dialog', { name: 'Bài viết của Minh Anh' })
    await details.getByRole('textbox', { name: 'Viết bình luận' }).waitFor()
    for (const viewport of [{ width: 1352, height: 977 }, { width: 1000, height: 460 }]) {
      await page.setViewportSize(viewport)
      const dock = await details.evaluate(modal => {
        const actions = modal.querySelector('.post-comments-post-footer').getBoundingClientRect()
        const composer = modal.querySelector('.post-comments-composer').getBoundingClientRect()
        const dialog = modal.getBoundingClientRect()
        const controls = [...modal.querySelectorAll('.post-comments-post-actions > button, .feed-comment-compose textarea')]
        return {
          aligned: Math.abs(actions.top - composer.top) < 1 && Math.abs(actions.right - composer.left) < 1,
          bounded: actions.bottom <= dialog.bottom && composer.bottom <= dialog.bottom,
          hitTargets: controls.length === 4 && controls.every(control => {
            const rect = control.getBoundingClientRect()
            const center = rect.left + rect.width / 2
            return [rect.top + 4, rect.bottom - 4].every(y => control.contains(document.elementFromPoint(center, y)))
          }),
        }
      })
      assert(Object.values(dock).every(Boolean),
        'Desktop details must show every control in the aligned bottom row at ' + viewport.width + '×' + viewport.height + ': ' + JSON.stringify(dock))
    }
    await page.setViewportSize({ width: 390, height: 700 })
    for (const width of [390, 320]) {
      await page.setViewportSize({ width, height: 700 })
      const mobile = await details.evaluate(node => {
        const bounds = selector => node.querySelector(selector).getBoundingClientRect()
        const post = bounds('.post-comments-original')
        const actions = bounds('.post-comments-post-footer')
        const thread = bounds('.post-comments-thread')
        const composer = bounds('.post-comments-composer')
        return {
          stacked: post.bottom <= actions.top && actions.bottom <= thread.top,
          composerVisible: composer.bottom <= innerHeight && composer.width <= innerWidth,
          noHorizontalScroll: node.scrollWidth <= node.clientWidth,
        }
      })
      assert(Object.values(mobile).every(Boolean),
        'Mobile details should preserve post, actions, and comments reading order: ' + JSON.stringify(mobile))
      await details.getByRole('button', { name: 'Bình luận', exact: true }).click()
      assert(await details.getByRole('textbox', { name: 'Viết bình luận' })
        .evaluate(input => input === document.activeElement), 'The post action should focus the commentary input')
    }
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('Post detail dock PASS: footer hit targets and aligned columns on desktop, stacked layout and composer focus on mobile')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  // The current Threads feed uses a different launcher and modal toolbar. Keep this
  // focused browser check independent of legacy sidebar, post card and Story checks.
  if (process.argv.includes('--smart-composer-only')) {
    await page.goto(origin + '/feed', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const feed = page.locator('[data-slot="threads-feed"]')
    const dialog = page.getByRole('dialog', { name: 'Tạo bài viết', exact: true })
    await feed.getByRole('button', { name: 'Có gì mới?', exact: true }).click()
    await dialog.waitFor({ state: 'visible' })
    const caption = dialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    const submit = dialog.locator('.post-composer-submit')
    const destination = dialog.getByRole('button', { name: 'Nơi đăng bài', exact: true })
    async function chooseDestination(value) {
      await destination.press('Enter')
      const menu = dialog.getByRole('menu', { name: 'Nơi đăng bài', exact: true })
      await menu.getByRole('menuitemradio', { name: value === 'topic' ? 'Chủ đề' : 'Trang cá nhân', exact: true }).click()
      await menu.waitFor({ state: 'hidden' })
    }
    assert(await submit.isDisabled(), 'Empty composer must not publish')
    await caption.fill('Bản nháp kiểm thử Composer')
    await chooseDestination('topic')
    assert(await submit.isDisabled(), 'Topic destination requires at least one topic')
    const topic = dialog.getByRole('textbox', { name: 'Chủ đề', exact: true })
    await topic.fill('Flutter')
    await topic.press('Enter')
    assert(await dialog.getByText('# Flutter', { exact: true }).isVisible(), 'Topic selection is visible')
    await topic.fill('New topic')
    const suggestion = dialog.locator('.post-topic-create')
    await suggestion.waitFor({ state: 'visible' })
    await submit.evaluate(button => {
      button.form.addEventListener('submit', event => {
        event.preventDefault()
        event.stopPropagation()
        button.dataset.submits = String(Number(button.dataset.submits || 0) + 1)
      }, { capture: true, once: true })
    })
    await submit.scrollIntoViewIfNeeded()
    const box = await submit.boundingBox()
    await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2)
    await page.mouse.down()
    const pressed = await submit.boundingBox()
    await page.mouse.up()
    assert(Math.abs(box.y - pressed.y) < 1 && await submit.getAttribute('data-submits') === '1',
      'Open suggestions must not shift Post or swallow the first click')
    await suggestion.waitFor({ state: 'hidden' })
    await topic.fill('')
    console.log('PASS: no layout shift or lost click with topic suggestions open')
    await chooseDestination('personal')
    assert(await dialog.getByText('# Flutter', { exact: true }).count() === 0, 'Personal destination hides topics')
    await chooseDestination('topic')
    assert(await dialog.getByText('# Flutter', { exact: true }).isVisible(), 'Switching destinations restores chosen topics')
    await chooseDestination('personal')
    const audience = dialog.getByRole('button', { name: 'Ai có thể xem bài viết' })
    await audience.press('ArrowDown')
    const menu = dialog.getByRole('menu', { name: 'Ai có thể xem bài viết' })
    await menu.getByRole('menuitemradio', { name: 'Công khai' }).press('ArrowDown')
    assert(await menu.getByRole('menuitemradio', { name: 'Bạn bè' }).evaluate(node => node === document.activeElement),
      'Audience picker supports keyboard navigation')
    await menu.getByRole('menuitemradio', { name: 'Bạn bè' }).press('Escape')
    await menu.waitFor({ state: 'detached' })
    assert(await dialog.isVisible(), 'Escape closes only the audience menu')
    await dialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
    const location = dialog.getByRole('textbox', { name: 'Địa điểm check-in' })
    await location.fill('Ha Noi')
    await dialog.getByRole('button', { name: 'Hà Nội', exact: true }).click()
    await dialog.getByText('Bài viết sẽ xuất hiện trên trang địa điểm này.').waitFor()
    await dialog.getByRole('button', { name: 'Gắn thẻ bạn bè' }).click()
    assert(await dialog.locator('.social-feed-checkin-field').count() === 0, 'Switching tool panels hides check-in')
    await dialog.getByRole('searchbox', { name: 'Tìm bạn bè để gắn thẻ' }).fill('Minh')
    await dialog.locator('.smart-tag-person').filter({ hasText: 'Minh Anh' }).click()
    assert(await dialog.locator('.smart-tag-chip').count() === 1, 'Tagged friend appears as a chip')
    await dialog.getByRole('button', { name: 'Cảm xúc', exact: true }).click()
    await dialog.locator('.smart-feeling-options').getByRole('button', { name: 'vui vẻ', exact: true }).click()
    assert(await dialog.locator('.smart-feeling-selected').count() === 1, 'Feeling is selected')
    await dialog.getByRole('button', { name: 'Nền chữ' }).click()
    await dialog.locator('.feed-background-palette button.bg-violet').click()
    assert(await dialog.locator('.feed-background-palette button.bg-violet').getAttribute('aria-pressed') === 'true', 'Background selection is retained')
    await dialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
    assert(await location.inputValue() === 'Hà Nội', 'Location survives switching tools')
    await caption.fill('x'.repeat(5000))
    assert(await submit.isDisabled(), 'Metadata and text must respect the 5000-character limit')
    await caption.fill('Bản nháp kiểm thử Composer')
    const fileChooserPromise = page.waitForEvent('filechooser')
    await dialog.getByRole('button', { name: 'Thêm ảnh hoặc video' }).click()
    await (await fileChooserPromise).setFiles([])
    assert(await dialog.isVisible() && await caption.inputValue() === 'Bản nháp kiểm thử Composer',
      'Canceling media picker preserves draft')
    // Public posts require a fresh GPS fix. Deny GPS before the first submit
    // and verify that failure never reaches the create endpoint.
    await page.context().clearPermissions()
    await page.evaluate(() => {
      const geo = navigator.geolocation
      window.__composerTestGeo = {
        watch: geo.watchPosition, current: geo.getCurrentPosition, clear: geo.clearWatch,
      }
      const reject = (_accept, onError) => {
        queueMicrotask(() => onError({ code: 1, message: 'Mock geolocation denied' }))
      }
      geo.watchPosition = (accept, error) => { reject(accept, error); return 1 }
      geo.getCurrentPosition = reject
      geo.clearWatch = () => {}
    })
    await submit.click()
    await dialog.locator('.profile-post-error').waitFor()
    assert(composerCreateAttempts === 0 && await caption.inputValue() === 'Bản nháp kiểm thử Composer'
      && await submit.isEnabled(), 'GPS denial preserves the draft and sends no create request')
    await page.evaluate(() => {
      const geo = navigator.geolocation
      geo.watchPosition = window.__composerTestGeo.watch
      geo.getCurrentPosition = window.__composerTestGeo.current
      geo.clearWatch = window.__composerTestGeo.clear
      delete window.__composerTestGeo
    })
    await page.context().grantPermissions(['geolocation'], { origin })
    composerCreateDelay = 9500
    composerRejectNextCreate = true
    await submit.click()
    try { await dialog.locator('.post-composer-submit[aria-busy="true"]').waitFor({ timeout: 12000 }) } catch (error) {
      console.error('Submission diagnostics:', { attempts: composerCreateAttempts, errors, body: (await page.locator('body').innerText()).slice(-3500) })
      throw error
    }
    assert(await submit.isDisabled() && await caption.isDisabled(), 'Pending submission locks submit and editor')
    await dialog.locator('form').evaluate(form => form.requestSubmit())
    await dialog.getByText('Đang chờ xác nhận. Bạn không cần bấm đăng lại.').waitFor({ timeout: 15000 })
    await dialog.locator('.profile-post-error').waitFor({ timeout: 20000 })
    assert(await dialog.isVisible() && await caption.inputValue() === 'Bản nháp kiểm thử Composer',
      'Rejected submission keeps the draft and editor')
    assert(composerCreateAttempts === 1 && await submit.isEnabled(), 'Exactly one POST while pending; retry is available after rejection')
    assert(await dialog.getByText('Đang chờ xác nhận. Bạn không cần bấm đăng lại.').count() === 0,
      'Long-wait fallback clears when request settles')
    composerCreateDelay = 0
    await submit.click()
    await dialog.waitFor({ state: 'hidden' })
    assert(lastFeedCreated?.placeId === 'vn-01', 'Explicit place ID survives GPS denial, rejection and retry')
    assert(composerCreateAttempts === 2 && lastFeedCreated?.content?.includes('📍 Hà Nội')
      && lastFeedCreated.content.includes('@minhanh') && lastFeedCreated.content.includes('vui vẻ')
      && lastFeedCreated.content.endsWith('Bản nháp kiểm thử Composer')
      && lastFeedCreated.background === 'violet' && lastFeedCreated.visibility === 'public',
      'Explicit retry submits the same metadata once: ' + JSON.stringify(lastFeedCreated))
    await feed.getByRole('button', { name: 'Có gì mới?', exact: true }).click()
    await dialog.waitFor({ state: 'visible' })
    assert(await caption.inputValue() === '' && await submit.isDisabled(), 'Successful publish resets the draft')
    await dialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await dialog.waitFor({ state: 'hidden' })
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('Smart Composer PASS: destination, audience keyboard, metadata, limit, canceled media, pending, long wait, rejection, single retry and reset')
    await page.goto(origin + '/discover?tab=places', {waitUntil:'domcontentloaded'})
    const places = page.locator('.explore-main-column')
    await places.getByRole('searchbox').fill('Ha Noi')
    await places.getByRole('button',{name:'Lưu địa điểm · Hà Nội'}).click()
    await places.getByRole('button',{name:'Bỏ lưu · Hà Nội'}).waitFor()
    await places.locator('a[href*="place=vn-01"]').click()
    await places.getByText('Place fixture',{exact:true}).waitFor()
    assert(await places.locator('a[href*="tab=topics"]').count() === 1, 'Place topic link')
    await page.setViewportSize({width:360,height:740})
    await places.getByText('Place fixture',{exact:true}).waitFor()
    assert(await places.evaluate(node => node.scrollWidth <= node.clientWidth + 1), 'Place page fits 360px')
    assert(errors.length === 0, 'Uncaught place errors: ' + errors.join(', '))
    console.log('Place discovery PASS: search, save, details, topic and 360px layout')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--mobile-post-composer-only')) {
    await page.goto(origin + '/feed', { waitUntil: 'domcontentloaded', timeout: 90000 })
    const launcher = page.locator('[data-slot="threads-feed"]')
    const prompt = launcher.getByRole('button', { name: 'Có gì mới?', exact: true })
    const dialog = page.getByRole('dialog', { name: 'Tạo bài viết', exact: true })
    for (const [width, height] of [[260, 480], [284, 642], [320, 568], [390, 844], [1586, 992]]) {
      await page.setViewportSize({ width, height })
      try { await prompt.click({ timeout: 12000 }) } catch (error) {
        console.error('Composer route:', page.url(), (await page.locator('body').innerText()).slice(0, 2500))
        throw error
      }
      await dialog.waitFor({ state: 'visible' })
      const toolbar = dialog.getByRole('group', { name: 'Thêm vào bài viết' })
      const more = toolbar.locator('.post-composer-more')
      const media = toolbar.getByRole('button', { name: 'Thêm ảnh hoặc video' })
      assert(await media.isVisible(), width + 'px: media action stays visible')
      if (width < 640) {
        assert(await more.isVisible() && await more.getAttribute('aria-expanded') === 'false',
          width + 'px: secondary tools start collapsed')
        await more.click()
        assert(await more.getAttribute('aria-expanded') === 'true', width + 'px: secondary tools expand')
      } else {
        assert(await more.isHidden(), width + 'px: desktop exposes actions without More')
      }
      const geometry = await toolbar.evaluate(node => {
        const modal = node.closest('dialog')
        const body = modal.querySelector('[data-slot="post-composer-scroll"]')
        const actions = [...node.querySelectorAll('button:not(.post-composer-more)')]
          .filter(button => button.getClientRects().length > 0)
          .map(button => button.getBoundingClientRect().toJSON())
        return { viewport: innerWidth, box: modal.getBoundingClientRect().toJSON(),
          width: body.clientWidth, scrollWidth: body.scrollWidth, actions }
      })
      assert(geometry.box.left >= -1 && geometry.box.right <= geometry.viewport + 1
        && geometry.scrollWidth <= geometry.width + 1
        && geometry.actions.length === 7 && geometry.actions.every(action => action.width >= (width < 640 ? 43.5 : 35.5) && action.height >= (width < 640 ? 43.5 : 35.5)
          && action.left >= geometry.box.left - 1 && action.right <= geometry.box.right + 1),
      width + 'px: seven reachable composer actions without horizontal overflow: ' + JSON.stringify(geometry))
      await dialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
      await dialog.getByRole('textbox', { name: 'Địa điểm check-in' }).waitFor()
      assert(await dialog.locator('[data-slot="post-composer-scroll"]').evaluate(body => body.scrollWidth <= body.clientWidth + 1),
        width + 'px: the open check-in panel must not cause horizontal overflow')
      const submit = dialog.locator('.post-composer-submit')
      assert(await submit.isDisabled(), width + 'px: empty check-in prevents publishing')
      await dialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
      await dialog.waitFor({ state: 'hidden' })
    }
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    // Simulate the reduced visual area when a mobile keyboard is open.
    await page.setViewportSize({ width: 390, height: 320 })
    await prompt.click()
    await dialog.waitFor({ state: 'visible' })
    const longCaption = dialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    await longCaption.fill('Một hành trình dài.\n'.repeat(60))
    await dialog.locator('.post-composer-more').click()
    const scroll = dialog.locator('[data-slot="post-composer-scroll"]')
    const scrollMetrics = await scroll.evaluate(node => {
      node.scrollTop = node.scrollHeight
      return { height: node.clientHeight, total: node.scrollHeight, top: node.scrollTop }
    })
    assert(scrollMetrics.height >= 90 && scrollMetrics.total > scrollMetrics.height && scrollMetrics.top > 0,
      'Short viewport must retain a usable scroll area: ' + JSON.stringify(scrollMetrics))
    const shortSubmit = dialog.locator('.post-composer-submit')
    await shortSubmit.scrollIntoViewIfNeeded()
    assert(await shortSubmit.evaluate(button => {
      const r = button.getBoundingClientRect()
      const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2)
      return hit === button || button.contains(hit)
    }), 'Publish remains reachable after the keyboard reduces viewport height')
    assert((await longCaption.inputValue()).length > 500, 'Long caption retained during viewport changes')
    await dialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await dialog.waitFor({ state: 'hidden' })
    console.log('PASS: responsive composer at 260, 284, 320, 390 and 1586px plus short-viewport scroll and publish reachability')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--socco-feed-layout-only')) {
    await page.goto(origin + '/feed')
    const headerAccount = page.locator('header.chatnet-appbar').getByRole('button', { name: 'Mở trang cá nhân' })
    for (const width of [320, 390]) {
      await page.setViewportSize({ width, height: 740 })
      await headerAccount.waitFor({ state: 'visible' })
      const geometry = await headerAccount.evaluate(button => {
        const rect = button.getBoundingClientRect()
        const avatar = button.querySelector('.app-header-avatar').getBoundingClientRect()
        const initials = button.querySelector('.avatar-initials').getBoundingClientRect()
        const centerY = (box) => box.top + box.height / 2
        return { target: rect.width >= 44 && rect.height >= 44 && rect.right <= innerWidth,
          circle: avatar.width >= 32 && avatar.width === avatar.height,
          centered: Math.abs(centerY(avatar) - centerY(rect)) < 1 &&
            Math.abs((avatar.left + avatar.right - rect.left - rect.right) / 2) < 1,
          initialsFit: initials.left >= avatar.left && initials.right <= avatar.right &&
            initials.top >= avatar.top && initials.bottom <= avatar.bottom,
          sameRow: [...button.parentElement.querySelectorAll('button')].every(action =>
            Math.abs(centerY(action.getBoundingClientRect()) - centerY(rect)) < 1) }
      })
      assert(Object.values(geometry).every(Boolean),
        'Mobile account avatar and header actions should stay centered and tappable at ' + width + 'px: ' + JSON.stringify(geometry))
    }
    const launcher = page.locator('.social-feed-launcher-prompt')
    const dialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    const audience = dialog.getByRole('button', { name: 'Ai có thể xem bài viết' })
    const menu = dialog.getByRole('menu', { name: 'Ai có thể xem bài viết' })
    for (const viewport of [{ width: 1440, height: 820 }, { width: 320, height: 380 }]) {
      await page.setViewportSize(viewport)
      await launcher.click()
      await audience.press('ArrowDown')
      const publicOption = menu.getByRole('menuitemradio', { name: 'Công khai' })
      await publicOption.waitFor()
      assert(await publicOption.evaluate(button => button === document.activeElement),
        'Opening the audience menu should focus the selected option')
      const privateOption = menu.getByRole('menuitemradio', { name: 'Chỉ mình tôi' })
      const fits = await menu.evaluate(panel => {
        const area = panel.getBoundingClientRect()
        return area.left >= 0 && area.right <= innerWidth && area.top >= 0 && area.bottom <= innerHeight
          && panel.scrollHeight <= panel.clientHeight + 1
          && [...panel.querySelectorAll('[role="menuitemradio"]')].every(option => {
            const rect = option.getBoundingClientRect()
            const topmost = document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2)
            return rect.top >= area.top && rect.bottom <= area.bottom && option.contains(topmost)
          })
      })
      assert(fits, 'All audience options should fit and be clickable before scrolling at ' + viewport.width + '×' + viewport.height)
      const bounds = await menu.boundingBox()
      assert(bounds && bounds.width <= 336, 'The audience picker should stay compact: ' + JSON.stringify(bounds))
      if (viewport.width === 1440) assert(await dialog.evaluate(node => node.clientWidth >= 650),
        'Desktop composer should use the widened dialog')
      await publicOption.press('End')
      assert(await privateOption.evaluate(button => button === document.activeElement), 'End should reach the last option')
      await privateOption.press('Escape')
      assert(await menu.count() === 0 && await audience.evaluate(button => button === document.activeElement),
        'Escape must close only the audience menu and restore focus')
      await audience.click()
      await privateOption.click()
      assert((await audience.textContent()).includes('Chỉ mình tôi'),
        'All three options should remain reachable in a short viewport')
      await audience.click()
      await publicOption.click()
      await dialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    }

    await page.setViewportSize({ width: 1440, height: 820 })
    const card = page.locator('.feed-post-card').first()
    const like = card.locator('.feed-like-button')
    const total = card.locator('.feed-post-likes svg')
    assert(await total.getAttribute('fill') === 'currentColor' && await like.locator('svg').getAttribute('fill') === 'none',
      'The total uses a filled heart independently of the outline on an unselected action')
    await Promise.all([
      page.waitForResponse(response => response.url().endsWith('/api/posts/88/reactions') && response.ok()),
      like.click(),
    ])
    await card.locator('.feed-post-likes').getByText('13 lượt thích').waitFor()
    await card.getByRole('button', { name: 'Bỏ thích bài viết' }).click()
    await card.locator('.feed-post-likes').getByText('12 lượt thích').waitFor()

    const commentToggle = card.getByRole('button', { name: 'Bình luận', exact: true })
    const inline = card.getByRole('region', { name: 'Bình luận về bài viết' })
    const originalURL = page.url()
    await commentToggle.click()
    await inline.getByRole('textbox', { name: 'Viết bình luận' }).waitFor()
    for (const width of [1440, 320]) {
      await page.setViewportSize({ width, height: 820 })
      const avatarFits = await inline.locator('.feed-comment-composer-avatar').evaluate(node => {
        const avatar = node.getBoundingClientRect()
        const initials = node.querySelector('.avatar-initials').getBoundingClientRect()
        const row = node.parentElement.getBoundingClientRect()
        return avatar.width === 36 && avatar.height === 36 &&
          Math.abs(avatar.top + avatar.height / 2 - row.top - row.height / 2) < 1 &&
          initials.left >= avatar.left && initials.right <= avatar.right &&
          initials.top >= avatar.top && initials.bottom <= avatar.bottom
      })
      assert(avatarFits, 'Inline comment initials must fit inside a centered circular avatar at ' + width + 'px')
    }
    await page.setViewportSize({ width: 1440, height: 820 })
    assert(page.url() === originalURL && await commentToggle.getAttribute('aria-expanded') === 'true',
      'Comments must expand below the card without leaving the feed')
    await inline.getByRole('textbox', { name: 'Viết bình luận' }).fill('Bình luận thử ngay trong bảng tin')
    await inline.getByRole('button', { name: 'Gửi bình luận' }).click()
    await inline.locator('.feed-comment-bubble').getByText('Bình luận thử ngay trong bảng tin', { exact: true }).waitFor()
    await inline.getByRole('button', { name: 'Trả lời Sovo Tester' }).click()
    await inline.getByRole('textbox', { name: 'Phản hồi Sovo Tester' }).fill('Phản hồi thử trong bảng tin')
    await inline.getByRole('button', { name: 'Gửi bình luận' }).click()
    await inline.locator('.feed-comment-replies .feed-comment-bubble').getByText('Phản hồi thử trong bảng tin').waitFor()
    const checkCommentTools = async (host) => {
      const rows = await host.locator('.feed-comment-actions').evaluateAll(actions => actions.map(row => {
        const centerY = node => { const box = node.getBoundingClientRect(); return box.top + box.height / 2 }
        const controls = [...row.children].filter(node => getComputedStyle(node).display !== 'none')
        const heart = row.querySelector('.lucide-heart')
        const menu = row.querySelector('.feed-comment-menu button')
        const bounds = row.getBoundingClientRect()
        return controls.every(node => Math.abs(centerY(node) - centerY(controls[0])) < 1 &&
          node.getBoundingClientRect().right <= bounds.right + 1) &&
          Math.abs(centerY(heart) - centerY(heart.parentElement)) < 1 &&
          Math.abs(centerY(menu.querySelector('svg')) - centerY(menu)) < 1
      }))
      assert(rows.length === 2 && rows.every(Boolean), 'Comment and reply actions must align without clipping: ' + JSON.stringify(rows))
    }
    for (const width of [1440, 390, 320]) {
      await page.setViewportSize({ width, height: 820 })
      await checkCommentTools(inline)
    }
    await page.setViewportSize({ width: 1440, height: 820 })
    await commentToggle.click()
    assert(await inline.count() === 0 && await commentToggle.getAttribute('aria-expanded') === 'false',
      'The comment button should collapse the inline thread')

    const details = page.getByRole('dialog', { name: 'Bài viết của Minh Anh' })
    await card.locator('.feed-post-text').click()
    await details.waitFor()
    assert(page.url() === originalURL && await launcher.count() === 1 &&
      await details.evaluate(node => node.matches(':modal')), 'Opening post content should overlay the existing feed on the same URL')
    assert(await details.locator('.post-comments-stats .lucide-heart').getAttribute('fill') === 'currentColor',
      'The dialog must also show a filled summary heart')
    await details.getByText('Bình luận thử ngay trong bảng tin', { exact: true }).waitFor()
    await details.getByRole('button', { name: 'Xem 1 phản hồi' }).click()
    const measure = () => details.evaluate(node => {
      const rect = selector => node.querySelector(selector).getBoundingClientRect()
      const post = rect('.post-comments-original')
      const thread = rect('.post-comments-thread')
      const form = rect('.feed-comment-form')
      const header = rect('.post-comments-modal-heading')
      return { stacked: thread.top >= post.bottom && Math.abs(thread.left - post.left) < 2,
        split: Math.abs(thread.top - post.top) < 2 && thread.left >= post.right - 1 && post.width > thread.width,
        composerOnRight: form.left >= post.right - 16,
        composerInViewport: form.bottom <= innerHeight && form.top > header.bottom,
        overflow: node.scrollWidth - node.clientWidth }
    })
    for (const viewport of [{ width: 1440, height: 820 }, { width: 390, height: 700 }]) {
      await page.setViewportSize(viewport)
      await checkCommentTools(details)
      const layout = await measure()
      const expected = viewport.width >= 900 ? layout.split && layout.composerOnRight : layout.stacked
      assert(expected && layout.composerInViewport && layout.overflow <= 1,
        'The dialog should split on desktop, stack on mobile and keep the composer visible: ' + JSON.stringify(layout))
    }
    await details.getByRole('button', { name: 'Bình luận', exact: true }).click()
    assert(await details.getByRole('textbox', { name: 'Viết bình luận' }).evaluate(input => input === document.activeElement),
      'The comment action should focus the pinned input')
    await page.keyboard.press('Escape')
    await details.waitFor({ state: 'hidden' })
    const openPost = card.getByRole('button', { name: 'Mở bài viết' })
    await openPost.press('Enter')
    await details.waitFor()
    await details.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
    assert(await openPost.evaluate(button => button === document.activeElement), 'Closing the post should restore focus')
    await page.goto(origin + '/feed/posts/88')
    await details.waitFor()
    await details.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
    await page.waitForURL(origin + '/feed')
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('SOCCO-60/62/63 PASS: popover without scroll, inline comments, responsive post dialog, legacy link, filled heart')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (postPreviewOnly) {
    for (const viewport of [{ width: 1440, height: 900 }, { width: 390, height: 844 }]) {
      await page.setViewportSize(viewport)
      await page.goto(origin + '/chat', { waitUntil: 'domcontentloaded' })
      await page.locator('.conversation-avatar-rail button[title="Minh Anh"], .desktop-conversation-rail-entry[title="Minh Anh"], .conversation-item')
        .filter({ visible: true }).first().click({ timeout: 12000 })
      const cards = page.getByRole('link', { name: 'Mở bài viết của Minh Anh', exact: true })
      const messages = page.locator('.message-link-preview-holder')
      await page.locator('[data-message-id="20"]').waitFor({ timeout: 15000 }).catch(async error => {
        throw new Error(error.message + '\n' + errors.join(', ') + '\n' + (await page.locator('body').innerText()).slice(0, 1600))
      })
      for (const holder of await messages.all()) {
        await holder.scrollIntoViewIfNeeded()
        await holder.getByText('Đang tải bài viết…').waitFor({ state: 'hidden', timeout: 15000 })
      }
      await cards.nth(1).waitFor({ timeout: 15000 })
      assert(await cards.count() === 2, 'Legacy and canonical links should both render post previews')
      for (const card of await cards.all()) {
        assert((await card.textContent()).includes(fixturePost.content), 'Shared post preview must show the caption')
        assert(await card.locator('img').getAttribute('src') === fixturePost.attachments[0].url,
          'Shared post preview must use the post image')
      }
      const unavailable = page.getByRole('link', { name: 'Mở bài viết ChatNet', exact: true })
      await unavailable.getByText('Bài viết không còn hoặc bạn không có quyền xem.').waitFor()
      assert(await unavailable.locator('img').count() === 0 && genericPreviewRequests === 0,
        'Unreadable posts must not reveal media or request a generic banner')
      await cards.first().click()
      await page.waitForURL(origin + '/feed/posts/88')
      await page.getByRole('dialog', { name: 'Bài viết của Minh Anh' }).waitFor()
    }
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('PASS: legacy/canonical post cards, attachment, unavailable post and same-tab opening on desktop and mobile')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--socco-61-65-only')) {
    await page.goto(origin + '/feed?filter=latest#unused-fragment')
    const feed = page.locator('.social-feed')
    const card = feed.locator('.feed-post-card').first()
    const rail = feed.locator('.social-feed-side')
    const suggestions = rail.getByRole('region', { name: 'Gợi ý kết nối' })
    const forbiddenCards = feed.locator('.social-feed-trending, .social-feed-translation')
    for (const viewport of [{ width: 1586, height: 992 }, { width: 1240, height: 640 }, { width: 1000, height: 820 }, { width: 390, height: 844 }]) {
      await page.setViewportSize(viewport)
      await card.waitFor({ state: 'visible' })
      if (viewport.width > 760) {
        await suggestions.getByRole('button', { name: 'Kết bạn' }).waitFor({ state: 'visible' })
        assert(await rail.locator('section').count() === 1, 'The rail should contain only connection suggestions')
      } else {
        await rail.waitFor({ state: 'hidden' })
      }
      assert(await forbiddenCards.count() === 0, 'Unused sidebar sections should stay out of the DOM, including with hashtagged posts')
    }
    await page.setViewportSize({ width: 1586, height: 992 })
    await page.context().grantPermissions(['clipboard-read', 'clipboard-write'], { origin })
    await card.getByRole('button', { name: 'Tùy chọn bài viết' }).click()
    await page.getByRole('button', { name: 'Sao chép liên kết' }).click()
    await page.getByText('Đã sao chép liên kết bài viết.', { exact: true }).waitFor()
    const copied = await page.evaluate(() => navigator.clipboard.readText())
    assert(copied === origin + '/feed/posts/88?ref=share', 'Copied permalink should include only the share source: ' + copied)
    const details = page.getByRole('dialog', { name: 'Bài viết của Minh Anh' })
    for (const link of [copied, origin + '/feed/posts/88', origin + '/?tab=feed&post=88']) {
      await page.goto(link)
      await details.getByText(fixturePost.content, { exact: true }).waitFor()
      await details.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
      await page.waitForURL(origin + '/feed')
    }
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('SOCCO-61/65 PASS: responsive suggestions, hidden sidebar cards, clipboard, direct and legacy post links')
    await browser.close()
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--composer-motion-only')) {
    await page.goto(origin + '/feed')
    const launcher = page.locator('.social-feed-launcher')
    const checkin = launcher.getByRole('button', { name: 'Check-in' })
    const dialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    const animations = [
      ['Ảnh / Video', '.feed-shortcut-icon > svg', ['feed-shortcut-photo-forward', 'feed-shortcut-photo-back']],
      ['Story', '.feed-shortcut-clapper-lid', ['feed-shortcut-clap']],
      ['Check-in', '.feed-shortcut-icon > svg', ['feed-shortcut-pin-hop']],
    ]
    const namesOf = (shortcut, selector) => shortcut.locator(selector).evaluateAll(nodes =>
      nodes.flatMap(node => node.getAnimations().map(animation => animation.animationName)))
    const closeCheckin = async () => {
      await dialog.getByRole('textbox', { name: 'Địa điểm check-in' }).waitFor()
      await dialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
      await dialog.waitFor({ state: 'detached' })
    }
    for (const width of [1440, 768, 390, 320]) {
      await page.setViewportSize({ width, height: 840 })
      await launcher.waitFor({ state: 'visible' })
      for (const [label, selector, names] of animations) {
        const shortcut = launcher.getByRole('button', { name: label })
        await shortcut.hover()
        const played = await namesOf(shortcut, selector)
        assert(names.every(name => played.includes(name)), label + ' must play its own animation: ' + played)
        if (label === 'Ảnh / Video') {
          const cards = await shortcut.locator(selector).evaluateAll(nodes => {
            const snapshot = at => nodes.map(node => {
              for (const animation of node.getAnimations()) {
                animation.pause()
                animation.currentTime = at
              }
              const css = getComputedStyle(node)
              return { transform: css.transform, layer: css.zIndex, angle: new DOMMatrix(css.transform).b,
                fill: getComputedStyle(node.querySelector('rect')).fill }
            })
            const start = snapshot(0)
            const swapped = snapshot(300)
            const end = snapshot(599)
            nodes.forEach(node => node.getAnimations().forEach(animation => animation.finish()))
            return { start, swapped, end }
          })
          assert(cards.start[0].angle < 0 && cards.start[1].angle === 0 &&
            cards.start[0].layer === '0' && cards.start[1].layer === '1' &&
            cards.start[1].fill !== 'none' && cards.start[1].fill !== 'transparent' &&
            cards.swapped[0].layer === '1' && cards.swapped[1].layer === '0' &&
            Math.abs(cards.end[0].angle) < .02 && cards.end[1].angle < -.2,
          'Photo cards must be readable, overlap with an opaque front, and exchange the same two poses')
        }
      }
      await page.emulateMedia({ reducedMotion: 'reduce' })
      await page.mouse.move(0, 0)
      await checkin.hover()
      assert((await namesOf(checkin, 'svg')).length === 0, 'Reduced motion must disable pin animation')
      await checkin.click()
      await closeCheckin()
      await page.emulateMedia({ reducedMotion: 'no-preference' })
      console.log('PASS: animated shortcuts and reduced motion at ' + width + 'px')
    }
    const touch = await page.context().newCDPSession(page)
    await touch.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 1 })
    await page.setViewportSize({ width: 390, height: 840 })
    const box = await checkin.boundingBox()
    assert(box, 'Check-in shortcut must be visible on touch devices')
    await touch.send('Input.dispatchTouchEvent', {
      type: 'touchStart', touchPoints: [{ x: box.x + box.width / 2, y: box.y + box.height / 2 }],
    })
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] })
    await dialog.getByRole('textbox', { name: 'Địa điểm check-in' }).waitFor()
    assert((await namesOf(checkin, 'svg')).includes('feed-shortcut-pin-hop'), 'Touch must replay the pin bounce')
    await closeCheckin()
    await page.waitForFunction(button => getComputedStyle(button).transform === 'none', await checkin.elementHandle())
    console.log('PASS: touch opens Check-in and plays the bounce')
    await touch.send('Emulation.setTouchEmulationEnabled', { enabled: false, maxTouchPoints: 1 })
    await page.setViewportSize({ width: 1440, height: 840 })
    await launcher.getByRole('button', { name: 'Bạn đang nghĩ gì?' }).click()
    const toolbar = dialog.getByRole('group', { name: 'Thêm vào bài viết' })
    const glyph = '.feed-shortcut-icon'
    const action = label => toolbar.getByRole('button', { name: label, exact: true })
    const allGlyphNodes = glyph + ' :is(svg, g, path)'
    for (const [label, names] of [
      ['Thêm ảnh hoặc video', ['feed-shortcut-photo-forward']],
      ['Nền chữ', ['composer-art-brush-behind', 'composer-art-brush-front', 'composer-art-ink']],
      ['Gắn thẻ bạn bè', ['composer-tag-visitor', 'composer-tag-resident', 'composer-tag-plus']],
      ['Cảm xúc', ['composer-face-happy', 'composer-face-sad', 'composer-face-crying']],
      ['Check-in địa điểm', ['feed-shortcut-pin-hop']],
    ]) {
      const button = action(label)
      await button.hover()
      const observed = await namesOf(button, allGlyphNodes)
      assert(names.every(name => observed.includes(name)), label + ' must play all assigned animations')
    }

    const sample = (button, selectors, phases) => button.locator(glyph).evaluate((root, args) => {
      const running = root.getAnimations({ subtree: true })
      const animations = running.filter(animation => animation.effect?.target?.closest('.feed-shortcut-icon') === root)
      if (!animations.length) throw Error('Toolbar glyph is not playing')
      const duration = animations[0].effect.getTiming().duration
      const looping = animations.every(animation => animation.effect.getTiming().iterations === Infinity)
      animations.forEach(animation => animation.pause())
      const frames = args.phases.map(phase => {
        animations.forEach(animation => { animation.currentTime = duration * phase })
        return Object.fromEntries(args.selectors.map(selector => {
          const style = getComputedStyle(root.querySelector(selector))
          const worldOpacity = Number(style.opacity) *
            (selector === '.composer-face-tear' ? Number(getComputedStyle(root.querySelector('.composer-face-crying')).opacity) : 1)
          return [selector, { opacity: worldOpacity, transform: style.transform, dash: parseFloat(style.strokeDashoffset) }]
        }))
      })
      return { looping, frames }
    }, { selectors, phases })

    const art = action('Nền chữ')
    await art.hover()
    const back = '.composer-art-brush--behind'
    const front = '.composer-art-brush--front'
    const ink = '.composer-art-ink'
    const paint = await sample(art, [back, front, ink, '.composer-art-board'], [0, .18, .45, .57, .85, 1])
    assert(paint.looping && paint.frames[1][back].opacity === 1 && paint.frames[1][front].opacity === 0 &&
      paint.frames[2][front].opacity === 1 && paint.frames[2][ink].dash > 0 &&
      paint.frames[3][ink].dash === 0 && paint.frames[4][back].opacity === 1 &&
      paint.frames[5][ink].opacity === 0 && paint.frames[5][front].opacity === 0 &&
      paint.frames[5]['.composer-art-board'].transform === paint.frames[0]['.composer-art-board'].transform,
      'The brush must emerge behind the palette, draw in front, duck behind, and return seamlessly')

    const tag = action('Gắn thẻ bạn bè')
    await tag.hover()
    const original = '.composer-tag-resident'
    const visitor = '.composer-tag-visitor'
    const plus = '.composer-tag-plus'
    const bump = await sample(tag, [original, visitor, plus], [0, .2, .46, .67, 1])
    const xOf = value => parseFloat(value.transform.split(',').at(-2))
    const yOf = value => parseFloat(value.transform.split(',').at(-1))
    assert(bump.looping && xOf(bump.frames[1][visitor]) > 0 &&
      xOf(bump.frames[2][original]) < 0 && xOf(bump.frames[2][plus]) < 0 &&
      bump.frames[3][original].opacity === 0 && yOf(bump.frames[3][plus]) < -4 &&
      bump.frames[4][plus].transform === bump.frames[0][plus].transform,
      'The incoming avatar must bump the first left while the plus slides and hops back')

    const mood = action('Cảm xúc')
    await mood.hover()
    const faces = ['.composer-face-idle', '.composer-face-happy', '.composer-face-sad', '.composer-face-crying']
    const expressions = await sample(mood, [...faces, '.composer-face-tear'], [0, .23, .46, .72, .95, 1])
    assert(expressions.looping &&
      expressions.frames.every((frame, index) => faces.findIndex(face => frame[face].opacity === 1) === [0, 1, 2, 3, 0, 0][index]) &&
      expressions.frames[3]['.composer-face-tear'].opacity > 0,
      'Feeling cycles through smile, sad and crying with tears and ends on the original face')

    // Re-entry gets a fresh animation instead of leaving the glyph at a sampled phase.
    await page.mouse.move(0, 0)
    await mood.hover()
    assert(await mood.locator(glyph).evaluate(root =>
      root.getAnimations({ subtree: true }).every(animation => animation.playState === 'running')),
    'Hovering the same icon again must restart its sequence')
    await page.mouse.move(0, 0)
    await tag.press('Tab')
    assert(await mood.locator(glyph).evaluate(root =>
      root.getAnimations({ subtree: true }).some(animation => animation.effect.getTiming().iterations === 1)),
    'Keyboard focus must keep finite playback')

    const feeling = toolbar.getByRole('button', { name: 'Cảm xúc', exact: true })
    await feeling.click()
    const feelingOptions = dialog.getByRole('group', { name: 'Chọn cảm xúc' })
    const openFeelingOptions = async () => {
      if (await feelingOptions.isVisible()) return
      await feeling.click()
      // A selected chip keeps the current tool active until the next toggle.
      if (!(await feelingOptions.isVisible())) await feeling.click()
      await feelingOptions.waitFor({ state: 'visible' })
    }
    const options = feelingOptions.getByRole('button')
    assert(await options.count() === 9, 'All nine feelings must remain available')
    const feelingMotions = new Set()
    for (const option of await options.all()) {
      await option.hover()
      const played = await namesOf(option, '.smart-feeling-emoji')
      assert(played.length === 1, 'Feeling must play one animation on hover')
      feelingMotions.add(played[0])
    }
    assert(feelingMotions.size === 9, 'All nine feelings should have distinct motions')
    const loved = dialog.getByRole('button', { name: 'hạnh phúc', exact: true })
    await loved.press('Tab')
    const excited = dialog.getByRole('button', { name: 'hào hứng', exact: true })
    await page.mouse.move(0, 0)
    assert((await namesOf(excited, '.smart-feeling-emoji')).includes('feed-feeling-cheer'),
      'Tab focus must animate the feeling without a pointer')
    await excited.press('Enter')
    const selected = dialog.locator('.smart-feeling-selected')
    assert((await selected.innerText()).includes('hào hứng') &&
      (await namesOf(selected, '.smart-feeling-emoji')).includes('feed-feeling-cheer'),
      'Keyboard selection must animate the selected emoji and preserve its label')

    // A touch selection also plays the feedback in the chip after the options close.
    await touch.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 1 })
    await page.setViewportSize({ width: 390, height: 840 })
    await openFeelingOptions()
    const sleepy = dialog.getByRole('button', { name: 'mệt mỏi', exact: true })
    await sleepy.scrollIntoViewIfNeeded()
    const sleepyBox = await sleepy.boundingBox()
    assert(sleepyBox, 'Sleepy feeling must be reachable at 390px')
    await touch.send('Input.dispatchTouchEvent', {
      type: 'touchStart', touchPoints: [{ x: sleepyBox.x + sleepyBox.width / 2, y: sleepyBox.y + sleepyBox.height / 2 }],
    })
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] })
    await selected.getByText(/Đang cảm thấy mệt mỏi/).waitFor()
    assert((await namesOf(selected, '.smart-feeling-emoji')).includes('feed-feeling-nod'),
      'Touch selection must animate the selected feeling')

    await touch.send('Emulation.setTouchEmulationEnabled', { enabled: false, maxTouchPoints: 1 })
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await openFeelingOptions()
    await dialog.getByRole('button', { name: 'bình yên', exact: true }).click()
    assert((await selected.innerText()).includes('bình yên') &&
      (await namesOf(selected, '.smart-feeling-emoji')).length === 0 &&
      (await namesOf(feeling, allGlyphNodes)).length === 0,
      'Reduced motion must suppress toolbar and emoji animations without preventing selection')
    console.log('PASS: composer icon choreography, loop closure, replay, nine feelings, keyboard, touch and reduced motion')
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join('; '))
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  await page.goto(origin)
  const sidebar = page.locator('.app-sidebar')
  await sidebar.waitFor()
  if (storyTextOnly) {
    const enterFeed = async () => {
      await page.goto(origin + '/feed')
      await page.locator('.social-feed').waitFor({ state: 'visible' })
    }
    await enterFeed()
    const create = page.getByRole('button', { name: 'Tạo Story mới', exact: true })
    await create.click()
    const composer = page.getByRole('dialog', { name: 'Tạo Story' })
    const choice = composer.getByRole('group', { name: 'Chọn loại tin' })
    const assertChooserLayout = async (width, height) => {
      await page.setViewportSize({ width, height })
      const bounds = await composer.boundingBox()
      // Saved-draft controls are not part of the two story type cards.
      const cards = [choice.getByRole('button', { name: 'Tạo tin có ảnh hoặc video', exact: true }),
        choice.getByRole('button', { name: 'Tạo tin dạng văn bản', exact: true })]
      const [left, right] = await Promise.all(cards.map(card => card.boundingBox()))
      assert(bounds && left && right, 'Story chooser must render both cards')
      const edge = bounds.x + bounds.width
      const bottom = bounds.y + bounds.height
      const leftInset = left.x - bounds.x
      const rightInset = edge - right.x - right.width
      const midpoint = bounds.x + bounds.width / 2
      const dims = JSON.stringify({ width, height, bounds, left, right })
      assert(Math.abs(midpoint - width / 2) < 2 && bounds.y >= 0 && bottom <= height + 1,
        'Story chooser should be horizontally centered and fit the viewport: ' + dims)
      assert(leftInset >= 14 && rightInset >= 14 && Math.abs(leftInset - rightInset) < 2
        && bottom - left.y - left.height >= 14 && right.x - left.x - left.width >= 12,
        'Cards must have even side insets and stay clear of the modal edges: ' + dims)
      assert(Math.abs(left.width - right.width) < 2 && Math.abs(left.height - right.height) < 2
        && Math.abs(left.y - right.y) < 2 && left.height >= 140 && left.height <= 300,
        'Cards must stay the same size without stretching: ' + dims)
    }
    await choice.waitFor()
    await assertChooserLayout(1440, 900)
    await assertChooserLayout(768, 520)
    await assertChooserLayout(320, 520)
    await page.setViewportSize({ width: 1440, height: 900 })
    await composer.getByRole('button', { name: 'Tạo tin dạng văn bản' }).click()
    const draft = composer.getByRole('textbox', { name: 'Nội dung tin' })
    const publish = composer.getByRole('button', { name: 'Đăng Story' })
    assert(await publish.isDisabled(), 'Blank Story must not publish')
    await draft.fill('ế'.repeat(201))
    assert(await publish.isDisabled(), 'Oversized Story must not publish')
    const text = 'Chào bạn!\nHẹn gặp lại ✨'
    await draft.fill(text)
    await composer.getByText('Xanh ngọc', { exact: true }).evaluate(label => label.closest('label').click())
    const preview = composer.getByRole('region', { name: 'Xem trước tin văn bản' })
    assert(await preview.getAttribute('data-story-background') === 'teal'
      && await preview.locator('p').textContent() === text, 'Preview must reflect current text and palette')
    rejectNextTextStory = true
    const rejected = page.waitForResponse(response => response.url().endsWith('/api/stories') && response.status() === 500)
    await publish.click()
    await rejected
    await composer.waitFor({ state: 'hidden' })
    const failed = page.locator('[data-slot="story-tray"]').getByRole('alert')
    await failed.waitFor()
    assert(await failed.getAttribute('aria-label') === 'Chưa xác nhận Story', 'A 500 response is an uncertain submission')
    assert(await failed.getByRole('button', { name: 'Thử lại' }).count() === 0, 'Uncertain Story submission must not expose blind retry')
    await failed.getByRole('button', { name: 'Hủy', exact: true }).click()
    await create.click()
    page.once('dialog', dialog => dialog.accept())
    await composer.getByRole('button', { name: 'Tiếp tục bản nháp' }).click()
    await draft.waitFor()
    assert(await draft.inputValue() === text, 'Uncertain submission must retain the editable draft')
    assert(await preview.getAttribute('data-story-background') === 'teal', 'Restored draft retains palette')
    const published = page.waitForResponse(response => response.url().endsWith('/api/stories') &&
      response.request().method() === 'POST' && response.ok())
    await publish.click()
    await published
    await composer.waitFor({ state: 'hidden' })
    await failed.waitFor({ state: 'hidden' })
    assert(lastStoryCreated?.text === text && lastStoryCreated?.background === 'teal'
      && !('attachment' in lastStoryCreated) && presignedUploads === 0, 'Text Story must be posted without media upload')
    await page.getByRole('button', { name: 'Xem tin của bạn', exact: true }).click()
    const viewer = page.getByRole('dialog', { name: 'Khoảnh khắc của Sovo Tester' })
    const content = viewer.locator('.story-screen-text')
    await content.waitFor()
    assert(await content.getAttribute('data-story-background') === 'teal'
      && await content.locator('p').textContent() === text, 'Viewer must show published text and palette')
    await viewer.getByRole('button', { name: 'Đóng', exact: true }).click()
    await page.reload()
    await enterFeed()
    await page.setViewportSize({ width: 390, height: 844 })
    await page.getByRole('button', { name: 'Xem tin của bạn', exact: true }).click()
    await content.waitFor()
    assert(await content.locator('p').isVisible(), 'Persisted text story must render on mobile')
    await viewer.getByRole('button', { name: 'Đóng', exact: true }).click()
    await create.click()
    await composer.getByRole('button', { name: 'Tạo tin dạng văn bản' }).click()
    await draft.waitFor()
    const bounds = await composer.boundingBox()
    assert(bounds && bounds.x >= 0 && bounds.x + bounds.width <= 391, 'Mobile composer fits viewport')
    await composer.getByRole('button', { name: 'Quay lại chọn loại tin', exact: true }).click()
    await assertChooserLayout(390, 844)
    const mediaPicker = page.waitForEvent('filechooser')
    await composer.getByRole('button', { name: 'Tạo tin có ảnh hoặc video' }).click()
    await (await mediaPicker).setFiles({
      name: 'story-test.png', mimeType: 'image/png',
      buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAGUlEQVR4nGMUr9rCQApgIkn1qIZRDUNKAwAUdQFl1VM3GAAAAABJRU5ErkJggg==', 'base64'),
    })
    const mediaComposer = page.getByRole('dialog', { name: 'Xem trước Story' })
    await mediaComposer.locator('canvas[aria-label="Story canvas"]').waitFor({ state: 'visible' })
    assert(presignedUploads === 0, 'Media preview must not upload before publish')
    const mediaPublish = mediaComposer.getByRole('button', { name: 'Đăng Story', exact: true })
    await mediaPublish.waitFor({ state: 'visible', timeout: 10000 }).catch(async error => {
      throw new Error('Media editor controls: ' + JSON.stringify(await mediaComposer.locator('button').evaluateAll(buttons => buttons.map(button => ({text: button.textContent, label: button.getAttribute('aria-label'), disabled: button.disabled, rect: button.getBoundingClientRect().toJSON()})))), { cause: error })
    })
    await Promise.all([
      page.waitForResponse(response => response.url().endsWith('/api/stories') &&
        response.request().method() === 'POST' && response.ok()).catch(async error => {
        throw new Error('Media publish failed; uploads=' + presignedUploads + '; UI: ' + (await page.locator('body').innerText()).slice(-2500), { cause: error })
      }),
      mediaPublish.click(),
    ])
    await mediaComposer.waitFor({ state: 'hidden' })
    assert(presignedUploads === 1 && lastStoryCreated?.attachment?.storageRef?.startsWith('story/1/'),
      'Media Story must publish using the unchanged attachment payload')
    await page.getByRole('button', { name: 'Xem tin của bạn', exact: true }).click()
    await viewer.getByRole('img', { name: 'story-test.png' }).waitFor({ state: 'visible' })
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('Story PASS: responsive chooser layout, text preview, validation, failed publish, mobile viewer and media upload')
    await browser.close()
    server.kill('SIGTERM')
    process.exit(0)
  }

  if (headerOnly) {
    const header = page.locator('main > .chatnet-appbar')
    for (const [path, label, navLabel] of [
      ['/chat', 'Tin nhắn', 'Tin nhắn'], ['/feed', 'Bảng tin', 'Bảng tin'],
      ['/discover', 'Khám phá', 'Khám phá'], ['/marketplace', 'Marketplace', 'Marketplace'],
      ['/contacts', 'Bạn bè', 'Bạn bè'], ['/notifications', 'Thông báo', 'Thông báo'], ['/profile', 'Hồ sơ cá nhân', 'Cá nhân'],
    ]) {
      await sidebar.getByRole('button', { name: navLabel, exact: true }).click()
      await header.waitFor({ state: 'visible' })
      await header.locator('.app-page-heading strong').getByText(label, { exact: true }).waitFor()
      await page.waitForFunction(() => document.querySelector('main > .chatnet-appbar')?.getBoundingClientRect().height >= 85)
      const size = await header.evaluate(node => ({
        height: node.getBoundingClientRect().height,
        background: getComputedStyle(node).backgroundColor,
      }))
      assert(Math.abs(size.height - 86) < 2 && size.background === 'rgb(255, 255, 255)',
        path + ': desktop Header must match 86px white Penpot shell: ' + JSON.stringify(size))
      await header.locator('.appbar-search-anchor input').waitFor({ state: 'visible' })
      await header.locator('.notification-appbar').waitFor({ state: 'visible' })
      await header.locator('.app-header-account').waitFor({ state: 'visible' })
    }
    await sidebar.getByRole('button', { name: 'Khám phá' }).click()
    const search = header.locator('.appbar-search')
    const box = await search.boundingBox()
    assert(Math.abs(box.height - 46) < 2 && Math.abs(box.width - 321) < 2,
      'Desktop Header search should be 321x46: ' + JSON.stringify(box))
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto(origin + '/chat')
    await page.locator('.conversation-avatar-rail').waitFor({ state: 'visible' })
    assert(await page.locator('.app-sidebar').isHidden(), 'Mobile desktop sidebar must remain hidden')
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 2),
      'Mobile layout must not overflow horizontally')
    assert(errors.length === 0, 'Header smoke test must not throw browser errors: ' + JSON.stringify(errors))
    console.log('Header Penpot smoke PASS: shared desktop topbar, seven routes, search and mobile conversation rail')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  if (commentsOnly) {
    await page.goto(origin + '/feed')
  } else {
    // A compact sidebar must not draw a vertical scrollbar over the chat content.
    const navScrollbars = await sidebar.locator('.app-sidebar-nav').evaluate(node => ({
      scrollbarWidth: getComputedStyle(node).scrollbarWidth,
      overflowY: getComputedStyle(node).overflowY,
    }))
    assert(navScrollbars.scrollbarWidth === 'none' && navScrollbars.overflowY === 'auto',
      'Navigation should remain scrollable without a visible scrollbar: ' + JSON.stringify(navScrollbars))
    await sidebar.getByRole('button', { name: 'Tin nhắn' }).click()
    const chatList = page.locator('.desktop-conversation-rail')
    await chatList.waitFor({ state: 'visible' })
    await chatList.locator('.desktop-conversation-rail-entry').first().waitFor({ state: 'visible' })
    assert(await chatList.locator('.desktop-conversation-rail-scroller').evaluate(node => getComputedStyle(node).overflowX === 'hidden'),
      'Avatar conversation rail must not show an accidental horizontal scrollbar')

    // Hover must stay open across the entire 250px flyout, not just the 76px icon rail.
    const mainBeforeHover = await page.locator('.modern-frame').boundingBox()
    const firstNavButton = sidebar.getByRole('button', { name: 'Bảng tin' })
    const firstNavBounds = await firstNavButton.boundingBox()
    const navY = firstNavBounds.y + firstNavBounds.height / 2
    await page.mouse.move(45, navY)
    await page.waitForTimeout(300)
    for (const x of [120, 190, 240]) {
      await page.mouse.move(x, navY)
      await page.waitForTimeout(80)
      const bounds = await sidebar.boundingBox()
      assert(bounds && Math.abs(bounds.width - 250) < 2,
        'Sidebar must remain expanded throughout its full hover area at x=' + x)
      assert(await firstNavButton.locator('span').evaluate(node => getComputedStyle(node).opacity === '1'),
        'Sidebar label must stay visible across the flyout at x=' + x)
    }
    const mainDuringHover = await page.locator('.modern-frame').boundingBox()
    assert(mainBeforeHover && mainDuringHover &&
      Math.abs(mainBeforeHover.x - mainDuringHover.x) < 1 &&
      Math.abs(mainBeforeHover.width - mainDuringHover.width) < 1,
      'Hover flyout must not move or resize the main page')
    await page.mouse.click(170, navY)
    await page.locator('.social-feed').waitFor({ state: 'visible' })
    await page.mouse.move(270, navY)
    await page.waitForTimeout(100)
    assert(Math.abs((await sidebar.boundingBox()).width - 76) < 2,
      'Sidebar must collapse only after the pointer leaves the 250px flyout')

    // Desktop social feed layout and interactions.
    await sidebar.getByRole('button', { name: 'Bảng tin' }).click()
  }
  const feed = page.locator('.social-feed')
  await feed.waitFor({ state: 'visible' })
  const feedCards = feed.locator(commentsOnly ? '.social-feed-center article[data-layout="thread"]' : '.social-feed-center .feed-post-card')
  await feedCards.first().waitFor({ state: 'visible' })
  if (commentsOnly) {
    await feedCards.first().getByRole('button', { name: 'Mở bài viết để bình luận' }).click()
    const commentsPage = page.locator('[data-slot="post-detail-scroll"]')
    await commentsPage.locator('.post-comments-thread-heading').waitFor({ state: 'visible' })

    const comment = 'Bình luận từ chi tiết bài viết'
    const commentComposer = commentsPage.locator('[data-slot="post-detail-composer"]')
    const viewport = page.viewportSize()
    await page.setViewportSize({ width: 390, height: 800 })
    const inlineText = commentComposer.getByRole('textbox', { name: 'Viết bình luận' })
    await inlineText.fill(comment)
    const [picker] = await Promise.all([
      page.waitForEvent('filechooser'),
      commentComposer.getByRole('button', { name: 'Đính kèm ảnh hoặc video' }).click(),
    ])
    const replyDialog = page.getByRole('dialog', { name: 'Bình luận' })
    const dialogText = replyDialog.getByRole('textbox')
    await picker.setFiles({
      name: 'reply.png', mimeType: 'image/png',
      buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZQAAAAASUVORK5CYII=', 'base64'),
    })
    const uploadedPhoto = replyDialog.getByRole('img', { name: 'reply.png' })
    await uploadedPhoto.waitFor({ state: 'visible' })
    await replyDialog.evaluate(node => Promise.all(node.getAnimations().map(animation => animation.finished)))
    await dialogText.focus()
    const focusStyle = await dialogText.evaluate(node => {
      const { outlineStyle, borderWidth, boxShadow } = getComputedStyle(node)
      return { outlineStyle, borderWidth, boxShadow }
    })
    assert(focusStyle.outlineStyle === 'none' && focusStyle.borderWidth === '0px'
      // Tailwind serializes an empty shadow as fully transparent zero-size layers.
      && focusStyle.boxShadow.replaceAll('rgba(0, 0, 0, 0) 0px 0px 0px 0px', 'none').split(', ').every(layer => layer === 'none'),
      'The focused reply field must remain borderless: ' + JSON.stringify(focusStyle))
    const photoBox = await uploadedPhoto.boundingBox()
    const textboxBox = await dialogText.boundingBox()
    const sendButton = replyDialog.locator('footer button')
    const sendBox = await sendButton.boundingBox()
    assert(await sendButton.isEnabled(), 'An uploaded photo makes the reply ready to send')
    // A trial click fails when Send is hidden or covered, without submitting the reply.
    await sendButton.click({ trial: true, timeout: 5000 })
    assert(photoBox && textboxBox && photoBox.y - textboxBox.y - textboxBox.height <= 16,
      'The uploaded photo must sit directly below the reply field')
    const dialogBox = await replyDialog.boundingBox()
    const footerInset = dialogBox && sendBox ? dialogBox.y + dialogBox.height - sendBox.y - sendBox.height : Infinity
    const dialogLayout = await replyDialog.evaluate(node => [node, ...node.children].map(element => {
      const styles = getComputedStyle(element)
      return [element.tagName, styles.display, styles.position, styles.height, styles.flex, styles.paddingBottom, styles.marginBottom]
    }))
    assert(footerInset >= 0 && footerInset <= 32, 'Send must stay at the bottom of the mobile dialog: ' + JSON.stringify({ footerInset, dialogBox, sendBox, dialogLayout, viewport: page.viewportSize() }))
    await uploadedPhoto.click()
    const mediaSlide = page.locator('[data-slot="media-slide"]:visible')
    await mediaSlide.waitFor({ state: 'visible' })
    const touch = await page.context().newCDPSession(page)
    await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: 190, y: 290 }] })
    await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: 190, y: 555 }] })
    await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] })
    await mediaSlide.waitFor({ state: 'hidden' })
    await touch.detach()
    await uploadedPhoto.waitFor({ state: 'visible' })
    await dialogText.fill('Nội dung chỉnh sửa trong hộp ảnh')
    await replyDialog.getByRole('button', { name: 'Hủy' }).click()
    const discard = page.getByRole('alertdialog', { name: 'Bỏ thay đổi?' })
    await discard.getByRole('button', { name: 'Tiếp tục soạn' }).click()
    await uploadedPhoto.waitFor({ state: 'visible' })
    await replyDialog.getByRole('button', { name: 'Hủy' }).click()
    await discard.getByRole('button', { name: 'Bỏ thay đổi' }).click()
    await replyDialog.waitFor({ state: 'hidden' })
    await page.setViewportSize(viewport)
    assert(await inlineText.inputValue() === comment, 'Discarding the photo composer must preserve the inline draft')
    assert(await commentComposer.getByRole('img', { name: 'reply.png' }).count() === 0, 'Discarded photos must stay out of the inline draft')
    await commentComposer.getByRole('button', { name: 'Gửi bình luận' }).click()
    const row = commentsPage.locator('[data-comment-id="501"]')
    await row.getByText(comment, { exact: true }).waitFor()
    assert(commentRequests === 1 && lastCommentPayload?.content === comment && !lastCommentPayload.attachments?.length,
      'The detail composer must submit through the existing comments API')

    const reply = 'Phản hồi bình luận bài viết'
    await row.getByRole('button', { name: 'Trả lời Sovo Tester' }).click()
    const replyComposer = commentsPage.locator('[data-slot="reply-composer"]')
    await replyComposer.getByRole('textbox').fill(reply)
    await replyComposer.getByRole('button', { name: 'Gửi bình luận' }).click()
    await commentsPage.locator('[data-comment-id="502"]').getByText(reply, { exact: true }).waitFor()
    assert(commentRequests === 2 && lastCommentPayload?.parentId === 501,
      'Reply submission must preserve the parent comment ID')
    await page.goto(origin + '/minhanh/post/88/media')
    const postSlide = page.locator('[data-slot="media-slide"]:visible')
    await postSlide.waitFor({ state: 'visible' })
    await page.keyboard.press('Escape')
    await postSlide.waitFor({ state: 'hidden' })

    assert(errors.length === 0, 'Comments smoke test must not throw browser errors: ' + JSON.stringify(errors))

    console.log('Post comments PASS: feed navigation, nested reply, swipe dismissal in the photo composer and fullscreen post media')
    await browser.close()
    browser = null
    server.kill('SIGTERM')
    process.exit(0)
  }
  if (!postHeaderOnly) {
  const socialGeometry = await page.evaluate(() => {
    const keys = ['[data-slot="story-tray"]', '.social-feed-launcher', '.social-feed-filter-bar',
      '.social-feed-center .feed-post-card', '.social-feed-suggestions']
    return Object.fromEntries(keys.map(key => {
      const rect = document.querySelector(key)?.getBoundingClientRect()
      return [key, rect ? {x:rect.x,y:rect.y,width:rect.width,height:rect.height} : null]
    }))
  })
  const approx = (actual, expected, tolerance=8) => Math.abs(actual - expected) <= tolerance
  for (const [selector, y] of [
    ['[data-slot="story-tray"]', 107],
    ['.social-feed-launcher', 286],
    ['.social-feed-suggestions', 107],
  ]) {
    const rect = socialGeometry[selector]
    assert(rect && approx(rect.y, y),
      'Social feed vertical alignment mismatch ' + selector + ': ' + JSON.stringify(socialGeometry))
  }
  const launcherRect = socialGeometry['.social-feed-launcher']
  const filterRect = socialGeometry['.social-feed-filter-bar']
  const firstPostRect = socialGeometry['.social-feed-center .feed-post-card']
  assert(launcherRect && launcherRect.height <= 85 && filterRect && firstPostRect
    && filterRect.y >= launcherRect.y + launcherRect.height + 8
    && filterRect.y <= launcherRect.y + launcherRect.height + 24
    && firstPostRect.y >= filterRect.y + filterRect.height + 8
    && firstPostRect.y <= filterRect.y + filterRect.height + 24,
    'Compact single-row composer must retain spacing without overlapping feed: '
      + JSON.stringify(socialGeometry))
  const centerRect = socialGeometry['[data-slot="story-tray"]']
  const sideRect = socialGeometry['.social-feed-suggestions']
  const centerWidth = centerRect.width
  const sideWidth = sideRect.width
  assert(centerWidth >= 540 && centerWidth <= 640 && sideWidth >= 260 && sideWidth <= 330
    && sideRect.x >= centerRect.x + centerWidth + 14
    && ['.social-feed-launcher', '.social-feed-filter-bar', '.social-feed-center .feed-post-card']
      .every(selector => approx(socialGeometry[selector].x, centerRect.x, 2)
        && approx(socialGeometry[selector].width, centerWidth, 2)),
    'Feed cards, composer and stories must share a compact central column next to a narrower rail: '
      + JSON.stringify(socialGeometry))
  }
  const postCard = feedCards.first()
  for (const width of [1586, 375, 320]) {
    await page.setViewportSize({ width, height: 992 })
    const headerGeometry = await postCard.evaluate(card => {
      const header = card.querySelector('.feed-post-header')
      const avatar = header?.querySelector('.avatar')
      const author = header?.querySelector('.feed-post-author')
      const name = author?.querySelector('strong')
      if (!header || !avatar || !author || !name) return null
      return Object.fromEntries([['card', card], ['header', header], ['avatar', avatar],
        ['author', author], ['name', name]].map(([key, node]) =>
        [key, node.getBoundingClientRect().toJSON()]))
    })
    assert(headerGeometry && headerGeometry.avatar.width >= 38 &&
      headerGeometry.avatar.right + 6 <= headerGeometry.author.left &&
      headerGeometry.author.right <= headerGeometry.card.right + 1 &&
      headerGeometry.name.left >= headerGeometry.author.left - 1 &&
      headerGeometry.name.right <= headerGeometry.author.right + 1 &&
      headerGeometry.header.width <= headerGeometry.card.width &&
      headerGeometry.avatar.top <= headerGeometry.author.bottom &&
      headerGeometry.avatar.bottom >= headerGeometry.author.top,
      'Newsfeed avatar must not overlap the author name at ' + width + 'px: ' + JSON.stringify(headerGeometry))
  }
  await page.setViewportSize({ width: 1586, height: 992 })
  if (postHeaderOnly) {
    const inspectRail = () => page.evaluate(() => {
      const selectors = ['.social-feed', '.social-feed-grid', '.social-feed-side', '.social-feed-search-card', '.social-feed-suggestions', '[data-slot="story-tray"]']
      return Object.fromEntries(selectors.map(key => {
        const element = document.querySelector(key)
        const rect = element?.getBoundingClientRect()
        const css = element && getComputedStyle(element)
        return [key, { top: rect?.top, height: rect?.height, position: css?.position, stickyTop: css?.top, scrollTop: element?.scrollTop, scrollHeight: element?.scrollHeight, clientHeight: element?.clientHeight }]
      }))
    })
    // The fixture normally fits within one screen. Force a longer feed to verify
    // the rail does not jump before sticky positioning engages.
    await page.locator('.social-feed-center').evaluate(el => { el.style.minHeight = '2200px' })
    const before = await inspectRail()
    await feed.evaluate(el => { el.scrollTop = 250 })
    await page.waitForTimeout(200)
    const after = await inspectRail()
    assert(before['.social-feed'].scrollTop === 0 && after['.social-feed'].scrollTop >= 200
      && Math.abs(before['.social-feed-side'].top - before['[data-slot="story-tray"]'].top) <= 2
      && Math.abs(after['.social-feed-side'].top - before['.social-feed-side'].top) <= 2,
      'Right rail must start aligned with feed and stay pinned while feed scrolls: ' + JSON.stringify({before, after}))
    const searchInput = page.locator('.social-feed-search-card [data-slot="search-field-input"]')
    await searchInput.focus()
    const focusRing = await page.locator('.social-feed-search-card [data-slot="search-field"]').evaluate(element => {
      const css = getComputedStyle(element)
      const parent = element.closest('.social-feed-side')
      const field = element.getBoundingClientRect()
      const rail = parent?.getBoundingClientRect()
      return { boxShadow: css.boxShadow,
        fieldLeft: field.left, fieldRight: field.right, railLeft: rail?.left, railRight: rail?.right }
    })
    assert(focusRing.boxShadow.includes('inset') && focusRing.boxShadow.includes('2px')
      && focusRing.railLeft !== undefined && focusRing.railRight !== undefined
      && focusRing.fieldLeft >= focusRing.railLeft && focusRing.fieldRight <= focusRing.railRight,
      'Search focus outline must remain fully visible inside the scrolling right rail: ' + JSON.stringify(focusRing))
    const feedBeforeTyping = await feed.locator('.feed-post-card').allTextContents()
    await searchInput.fill('   ')
    await searchInput.press('Enter')
    assert(!new URL(page.url()).pathname.startsWith('/search'), 'Blank query must not navigate')
    await searchInput.fill('xin chào & bạn')
    await page.waitForTimeout(350)
    assert(JSON.stringify(await feed.locator('.feed-post-card').allTextContents()) === JSON.stringify(feedBeforeTyping), 'Typing in global search must not filter feed posts')
    await searchInput.press('Enter')
    await page.waitForURL(url => url.pathname === '/search' && url.searchParams.get('q') === 'xin chào & bạn')
    assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join(', '))
    console.log('PASS: Global search submit, pinned right rail, visible inset search focus ring and post author alignment')
    await browser.close()
    server.kill('SIGTERM')
    process.exit(0)
  }
  const postActions = postCard.locator('.feed-post-toolbar > button')
  assert(await postActions.count() === 4,
    'Post must show exactly four equal actions: Like, Comment, Share, Save')
  assert(await postCard.locator('.feed-reaction-control, .feed-reaction-picker').count() === 0,
    'Post must use a single heart reaction without a multi-reaction menu')
  const heartButton = postCard.getByRole('button', { name: 'Thích bài viết' })
  assert(await heartButton.locator('svg.lucide-heart').count() === 1,
    'Post Like button must use a heart icon')
  await heartButton.hover()
  assert(await postCard.locator('.feed-reaction-picker').count() === 0,
    'Hovering Like must not open a reaction picker')
  const postGeometry = await postCard.evaluate(card => {
    const buttons = [...card.querySelectorAll('.feed-post-toolbar > button')]
    const boxes = buttons.map(button => button.getBoundingClientRect())
    const toolbar = card.querySelector('.feed-post-toolbar')
    return {
      columns: getComputedStyle(toolbar).gridTemplateColumns,
      buttonWidths: boxes.map(box => box.width),
      reactionSummary: Boolean(card.querySelector('.feed-post-likes svg.lucide-heart')),
      mediaWidth: card.querySelector('.feed-media-preview img')?.getBoundingClientRect().width,
      cardWidth: card.getBoundingClientRect().width,
      mediaBoxes: ['.feed-media-preview', '.media-attachments', '.media-item', '.media-image-button', '.media-item img']
        .map(selector => {
          const elem = card.querySelector(selector)
          const rect = elem?.getBoundingClientRect()
          return { selector, width: rect?.width, left: rect?.left, maxWidth: elem ? getComputedStyle(elem).maxWidth : null, display: elem ? getComputedStyle(elem).display : null }
        }),
    }
  })
  assert(postGeometry.reactionSummary
    && postGeometry.buttonWidths.length === 4
    && postGeometry.buttonWidths.every(width => Math.abs(width - postGeometry.buttonWidths[0]) <= 2)
    && postGeometry.mediaWidth >= postGeometry.cardWidth - 70,
    'Post card should align four action columns and show full-width media: ' + JSON.stringify(postGeometry))
  const feedImage = postCard.locator('.feed-media-preview .media-count-1 .media-item img').first()
  await feedImage.evaluate(image => image.decode())
  async function verifyUncroppedFeedImage() {
    const image = await feedImage.evaluate(element => {
      const rect = element.getBoundingClientRect()
      const css = getComputedStyle(element)
      return {
        width: rect.width,
        height: rect.height,
        naturalWidth: element.naturalWidth,
        naturalHeight: element.naturalHeight,
        fit: css.objectFit,
        maxHeight: css.maxHeight,
      }
    })
    const allowedHeight = Number.parseFloat(image.maxHeight)
    const naturalDisplayHeight = image.width * image.naturalHeight / image.naturalWidth
    assert(image.naturalWidth > 0 && image.naturalHeight > 0
      && image.fit === 'contain' && allowedHeight > 0 && allowedHeight <= 440
      && Math.abs(image.height - Math.min(naturalDisplayHeight, allowedHeight)) <= 2,
      'Single feed photo must be height-limited while displaying its full contents: ' + JSON.stringify(image))
  }
  await verifyUncroppedFeedImage()
  if (mediaOnly) {
    const popups = []
    page.on('popup', popup => { popups.push(popup.url()); void popup.close() })
    const viewer = page.getByRole('dialog', { name: 'Xem ảnh và video' })

    await postCard.getByRole('button', { name: 'Xem bài viết có ảnh Đà Lạt' }).click()
    const postComments = page.locator('.post-comments-page')
    await postComments.waitFor({ state: 'visible' })
    assert(await viewer.count() === 0, 'Feed image should open post comments, not the image viewer')
    assert(popups.length === 0, 'Clicking feed image must not open S3')
    // Start the chat portion without the post=... deep-link that keeps Feed active.
    await page.goto(origin)
    await sidebar.getByRole('button', { name: 'Tin nhắn' }).click()
    await page.locator('.desktop-conversation-rail-entry').first().click()
    const chatImages = page.locator('.chat-message-media .media-image-button')
    try {
      await chatImages.first().waitFor({ state: 'visible', timeout: 9000 })
    } catch (error) {
      console.log('MEDIA ERRORS', JSON.stringify(errors), 'server', serverLog.slice(-900))
      console.log('MEDIA DEBUG', JSON.stringify(await page.evaluate(() => ({
        url: location.href,
        active: Boolean(document.querySelector('.social-chat-layout.has-active')),
        visibleMessages: document.querySelector('.social-chat-layout .messages')?.innerText.slice(0, 700),
        mediaItems: document.querySelectorAll('.chat-message-media').length,
        images: document.querySelectorAll('.media-image-button').length,
        chatListVisible: Boolean(document.querySelector('.zalo-conversation-list')),
        chatListItems: [...document.querySelectorAll('.zalo-conversation-list .conversation-item')].slice(0,3).map(element => ({name: element.innerText.slice(0,60), active: element.className})),
        mainSnippet: document.querySelector('main')?.innerText.slice(0,400),
        bodySnippet: document.body.innerText.slice(0,450),
      }))))
      throw error
    }
    assert(await chatImages.count() === 2, 'Chat fixture must show two image attachments')
    const thumbs = await chatImages.locator('img').evaluateAll(async images => {
      await Promise.all(images.map(img => img.decode()))
      return images.map(img => {
        const rect = img.getBoundingClientRect()
        const css = getComputedStyle(img)
        return {
          width: rect.width, height: rect.height,
          naturalWidth: img.naturalWidth, naturalHeight: img.naturalHeight,
          fit: css.objectFit, aspect: css.aspectRatio, minHeight: css.minHeight,
        }
      })
    })
    assert(thumbs.length === 2 && thumbs.some(img => img.naturalHeight > img.naturalWidth)
      && thumbs.some(img => img.naturalWidth > img.naturalHeight)
      && thumbs.every(img => img.width <= 221 && img.height <= 221
        && img.fit === 'contain' && img.aspect === 'auto'
        && img.minHeight === '0px' && img.naturalWidth > 0 && img.naturalHeight > 0
        && Math.abs(img.width / img.height - img.naturalWidth / img.naturalHeight) < 0.025),
      'Landscape and portrait thumbnails must retain the exact original aspect ratio: ' + JSON.stringify(thumbs))
    await chatImages.first().click()
    await viewer.waitFor({ state: 'visible' })
    assert(await viewer.locator('.media-viewer-content img').isVisible(),
      'Chat image must open in the in-app media viewer')
    async function measurePreview() {
      return viewer.locator('.media-viewer-content img').evaluate(async img => {
        await img.decode()
        const rect = img.getBoundingClientRect()
        const frame = img.parentElement.getBoundingClientRect()
        return {
          fit: getComputedStyle(img).objectFit,
          width: rect.width, height: rect.height,
          naturalWidth: img.naturalWidth, naturalHeight: img.naturalHeight,
          frameWidth: frame.width, frameHeight: frame.height,
        }
      })
    }
    function assertUncroppedPreview(info, label) {
      assert(info.fit === 'contain' && info.naturalWidth > 0 && info.naturalHeight > 0
        && info.width <= Math.min(info.frameWidth, info.naturalWidth) + 1
        && info.height <= Math.min(info.frameHeight, info.naturalHeight) + 1
        && Math.abs(info.width / info.height - info.naturalWidth / info.naturalHeight) < 0.025,
        label + ': image should be fully visible and never upscaled beyond original pixels: ' + JSON.stringify(info))
    }
    assertUncroppedPreview(await measurePreview(), 'Landscape preview')
    await viewer.getByRole('button', { name: 'Ảnh tiếp theo' }).click()
    assert(await viewer.locator('.media-viewer-heading span').innerText() === '2 / 2',
      'Chat image viewer must navigate attachments')
    assertUncroppedPreview(await measurePreview(), 'Portrait preview')
    await page.keyboard.press('ArrowLeft')
    assert(await viewer.locator('.media-viewer-heading span').innerText() === '1 / 2',
      'Chat image viewer must navigate by keyboard')
    await viewer.getByRole('button', { name: 'Đóng trình xem ảnh' }).click()
    await viewer.waitFor({ state: 'detached' })

    await page.locator('.chat-head button[aria-label="Thông tin hội thoại"]:visible').first().click()
    await page.locator('.social-chat-details').getByRole('button', { name: 'Ảnh & video' }).click()
    const sharedDialog = page.getByRole('dialog', { name: 'Nội dung đã chia sẻ' })
    await sharedDialog.waitFor({ state: 'visible' })
    await sharedDialog.locator('.shared-media-card').first().click()
    await viewer.waitFor({ state: 'visible' })
    assert(await viewer.locator('.media-viewer-content img').isVisible(),
      'Shared media must open in the same viewer')
    await page.keyboard.press('Escape')
    await viewer.waitFor({ state: 'detached' })
    assert(await sharedDialog.isVisible(), 'Closing media viewer must preserve the shared content dialog')
    assert(popups.length === 0, 'Feed, chat and shared media must not open external browser tabs')
    await page.setViewportSize({ width: 390, height: 844 })
    await sharedDialog.locator('.shared-media-card').first().click()
    await viewer.waitFor({ state: 'visible' })
    assertUncroppedPreview(await measurePreview(), 'Mobile landscape preview')
    await viewer.getByRole('button', { name: 'Ảnh tiếp theo' }).click()
    assertUncroppedPreview(await measurePreview(), 'Mobile portrait preview')
    const mobileImage = await viewer.locator('.media-viewer-content img').boundingBox()
    assert(mobileImage && mobileImage.x >= 0 && mobileImage.y >= 0
      && mobileImage.x + mobileImage.width <= 391
      && mobileImage.y + mobileImage.height <= 845,
      'Mobile portrait photo must fit fully within the viewport: ' + JSON.stringify(mobileImage))
    await viewer.getByRole('button', { name: 'Đóng trình xem ảnh' }).click()
    await viewer.waitFor({ state: 'detached' })
    assert(popups.length === 0, 'Mobile media preview must not open an external tab')
    console.log('Media viewer PASS: desktop/mobile feed/chat/shared, no external tabs, carousel, keyboard, escape')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  const likeLayout = await postCard.evaluate(card => {
    const row = card.querySelector('.feed-post-engagement')
    const likes = card.querySelector('.feed-post-likes')
    const comments = card.querySelector('.feed-post-conversation-stats')
    const rowBox = row.getBoundingClientRect(), likesBox = likes.getBoundingClientRect(), commentsBox = comments.getBoundingClientRect()
    return {
      rowLeft: rowBox.left, rowRight: rowBox.right,
      likesLeft: likesBox.left, likesRight: likesBox.right,
      commentsLeft: commentsBox.left, commentsRight: commentsBox.right,
      likesCentered: Math.abs(likesBox.y - commentsBox.y) <= 4,
    }
  })
  assert(likeLayout.likesLeft - likeLayout.rowLeft < 20
    && likeLayout.rowRight - likeLayout.commentsRight < 20
    && likeLayout.commentsLeft > likeLayout.likesRight
    && likeLayout.likesCentered,
    'Post engagement count must align left and comments right in one row: ' + JSON.stringify(likeLayout))
  if (process.argv.includes('--likes-only')) {
    const summaryHeart = postCard.locator('.feed-post-likes svg.lucide-heart')
    assert(await summaryHeart.getAttribute('fill') === 'currentColor',
      'The likes total uses a filled heart before the viewer likes the post')
    assert(await postCard.locator('.feed-like-button svg').getAttribute('fill') === 'none',
      'The unselected like action remains outlined')
    const firstLike = postCard.getByRole('button', { name: 'Thích bài viết' })
    await firstLike.click()
    await postCard.getByRole('button', { name: 'Bỏ thích bài viết' }).waitFor()
    assert(await postCard.locator('.feed-post-likes').innerText() === '13 lượt thích', 'Like count must update after React')
    await postCard.locator('.visitor-name-link').click()
    const visitor = page.getByRole('dialog', { name: 'Trang cá nhân người dùng' })
    await visitor.locator('.post').first().waitFor({ state: 'visible' })
    const visitorAlignment = await visitor.locator('.post').first().evaluate(card => {
      const row = card.querySelector('.feed-post-engagement').getBoundingClientRect()
      const likes = card.querySelector('.feed-post-likes').getBoundingClientRect()
      const comments = card.querySelector('.feed-post-conversation-stats').getBoundingClientRect()
      return { rowLeft: row.left, rowRight: row.right, likesLeft: likes.left, likesRight: likes.right, commentsLeft: comments.left, commentsRight: comments.right }
    })
    assert(visitorAlignment.likesLeft - visitorAlignment.rowLeft < 20
      && visitorAlignment.rowRight - visitorAlignment.commentsRight < 20
      && visitorAlignment.commentsLeft > visitorAlignment.likesRight,
      'Profile timeline like summary must align left, comments right: ' + JSON.stringify(visitorAlignment))
    assert(await visitor.locator('.post').first().getByRole('button', { name: 'Bỏ thích bài viết' }).locator('svg.lucide-heart').count() === 1,
      'Profile timeline must share the heart button')
    await visitor.getByRole('button', { name: 'Quay lại', exact: true }).click()
    await visitor.waitFor({ state: 'detached' })
    await postCard.getByRole('button', { name: 'Mở bài viết', exact: true }).click()
    const detail = page.locator('.post-comments-page')
    await detail.waitFor({ state: 'visible' })
    await page.mouse.move(500, 250)
    await page.waitForTimeout(180)
    const detailFrame = await page.locator('.modern-frame').boundingBox()
    assert(Math.abs((await sidebar.boundingBox()).width - 76) < 2,
      'Post detail must not force the sidebar open')
    assert(detailFrame && Math.abs(detailFrame.x - mainBeforeHover.x) < 1,
      'Post detail must not shift main content to accommodate a permanently expanded sidebar')
    assert(await detail.evaluate(node => node.matches(':modal')),
      'Opening a post should keep underlying navigation in place but inactive until dismissed')
    const detailLike = detail.getByRole('button', { name: 'Bỏ thích bài viết' })
    assert(await detailLike.locator('svg.lucide-heart').count() === 1
      && await detail.locator('.post-comments-stats .lucide-heart').getAttribute('fill') === 'currentColor',
      'Post detail must use the same heart for controls and stats')
    assert(await detail.locator('.feed-reaction-control,.feed-reaction-picker').count() === 0,
      'Post detail must not show legacy multi-reaction picker')
    const detailActions = detail.locator('.post-comments-post-actions > button')
    const widths = await detailActions.evaluateAll(buttons => buttons.map(button => button.getBoundingClientRect().width))
    assert(widths.length === 3 && widths.every(width => Math.abs(width - widths[0]) < 2),
      'Post detail controls must have equal widths: ' + JSON.stringify(widths))
    await detailLike.click()
    await detail.getByRole('button', { name: 'Thích bài viết' }).waitFor()
    console.log('Like consistency PASS: summary alignment, heart icon in feed/detail, toggle/untoggle, equal action widths')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  mkdirSync('output/playwright/layout', { recursive: true })
  await page.screenshot({ path: 'output/playwright/layout/feed-post-single-heart.png' })
  // The post editor should start short, expand with text, and shrink back without its own scrollbar.
  await feed.locator('.social-feed-launcher-prompt').click()
  const createDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
  await createDialog.waitFor({ state: 'visible' })
  const postInput = createDialog.getByRole('textbox', { name: 'Nội dung bài viết' })
  await postInput.fill('xinh quá nhé')
  const measureComposer = () => postInput.evaluate(field => ({
    height: field.getBoundingClientRect().height,
    contentHeight: field.scrollHeight,
    overflowY: getComputedStyle(field).overflowY,
    resize: getComputedStyle(field).resize,
  }))
  const shortComposer = await measureComposer()
  assert(shortComposer.height <= 85 && shortComposer.overflowY === 'hidden'
    && shortComposer.resize === 'none',
    'Short post text must not create a large editor or an internal scrollbar: ' + JSON.stringify(shortComposer))
  await postInput.fill(Array(30).fill('Hôm nay mình muốn chia sẻ một câu chuyện').join(' '))
  const longComposer = await measureComposer()
  assert(longComposer.height > shortComposer.height + 80
    && longComposer.height >= longComposer.contentHeight - 2,
    'Post editor should grow as the caption wraps: ' + JSON.stringify(longComposer))
  await postInput.fill('xinh quá nhé')
  const shrunkComposer = await measureComposer()
  assert(Math.abs(shrunkComposer.height - shortComposer.height) < 3,
    'Post editor must shrink again when text is removed: ' + JSON.stringify(shrunkComposer))
  // Native file-input cancel events bubble to the surrounding <dialog>. Canceling
  // a picker must not be interpreted as a request to close the post composer.
  const composerMediaInput = createDialog.locator('input[type="file"][aria-label="Chọn ảnh hoặc video cho bài viết"]')
  await composerMediaInput.evaluate(input => {
    input.dispatchEvent(new Event('cancel', { bubbles: true }))
  })
  assert(await createDialog.isVisible() && await postInput.inputValue() === 'xinh quá nhé',
    'Canceling the media file picker must leave the create-post dialog open with the existing draft')
  await createDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
  await createDialog.waitFor({ state: 'detached' })
  if (process.argv.includes('--legacy-smart-composer-only')) {
    const launcher = feed.locator('.social-feed-launcher')
    assert(await launcher.locator('.social-feed-launcher-publish').count() === 0,
      'Feed must not show a separate create-post button')
    const quickButtons = launcher.locator('.social-feed-launcher-shortcuts > button')
    assert(await quickButtons.count() === 3
      && await quickButtons.evaluateAll(buttons => buttons.every(button => !button.textContent.trim())),
      'Media, Story and Check-in shortcuts must be three icon-only buttons')
    const assertLauncherRow = async (label) => {
      const layout = await launcher.evaluate(root => {
        const prompt = root.querySelector('.social-feed-launcher-prompt').getBoundingClientRect()
        const actions = [...root.querySelectorAll('.social-feed-launcher-shortcuts > button')]
        const buttons = actions.map(button => button.getBoundingClientRect())
        const rootRect = root.getBoundingClientRect()
        return {
          prompt: { right: prompt.right, centerY: prompt.y + prompt.height / 2 },
          buttons: buttons.map(rect => ({ left: rect.left, right: rect.right, centerY: rect.y + rect.height / 2 })),
          rootRight: rootRect.right,
          colors: actions.map(button => getComputedStyle(button).color),
        }
      })
      assert(layout.buttons.length === 3 && layout.buttons[0].left >= layout.prompt.right - 2
        && layout.buttons[2].right <= layout.rootRight + 1
        && layout.buttons.every(button => Math.abs(button.centerY - layout.prompt.centerY) <= 5),
        label + ' prompt and actions must remain on the same row, icons on the right: ' + JSON.stringify(layout))
      assert(new Set(layout.colors).size === 3,
        label + ' must use three distinct accent colors: ' + JSON.stringify(layout.colors))
    }
    await assertLauncherRow('Desktop')
    const storyShortcut = launcher.getByRole('button', { name: 'Story' })
    await storyShortcut.hover()
    await page.waitForFunction(() => {
      const button = document.querySelector('.social-feed-launcher-shortcuts button[aria-label="Story"]')
      return button && getComputedStyle(button, '::after').opacity === '1'
    })
    assert((await storyShortcut.evaluate(button => getComputedStyle(button, '::after').content)).includes('Tạo Story'),
      'Hovering a shortcut icon must reveal its descriptive tooltip')
    await launcher.getByRole('button', { name: 'Check-in' }).click()
    const checkinDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    await checkinDialog.waitFor({ state: 'visible' })
    const locationInput = checkinDialog.getByRole('textbox', { name: 'Địa điểm check-in' })
    assert(await locationInput.isVisible(), 'Check-in shortcut must open the location form')
    const audienceTrigger = checkinDialog.getByRole('button', { name: 'Ai có thể xem bài viết' })
    assert(await audienceTrigger.isVisible() && (await audienceTrigger.textContent()).includes('Công khai'),
      'Audience selector should be a styled compact pill near the author')
    await audienceTrigger.click()
    const audienceMenu = checkinDialog.getByRole('menu', { name: 'Ai có thể xem bài viết' })
    assert(await audienceMenu.isVisible() && await audienceMenu.getByRole('menuitemradio').count() === 3,
      'Audience menu should show three clear privacy options')
    await audienceMenu.getByRole('menuitemradio', { name: 'Bạn bè' }).click()
    assert((await audienceTrigger.textContent()).includes('Bạn bè') && await audienceTrigger.getAttribute('aria-expanded') === 'false',
      'Choosing friends must update audience and close the menu')
    await audienceTrigger.click()
    await audienceMenu.getByRole('menuitemradio', { name: 'Chỉ mình tôi' }).click()
    assert((await audienceTrigger.textContent()).includes('Chỉ mình tôi'),
      'Choosing private audience must update the compact trigger')
    await audienceTrigger.click()
    await audienceMenu.getByRole('menuitemradio', { name: 'Công khai' }).click()
    await audienceTrigger.click()
    await audienceMenu.getByRole('menuitemradio', { name: 'Công khai' }).press('Escape')
    assert(await checkinDialog.isVisible() && await audienceMenu.count() === 0,
      'Escape must only dismiss the audience menu, not the create-post dialog')
    await audienceTrigger.press('ArrowDown')
    const publicOption = audienceMenu.getByRole('menuitemradio', { name: 'Công khai' })
    assert(await publicOption.evaluate(option => document.activeElement === option), 'Keyboard opening should focus the selected audience')
    await publicOption.press('ArrowDown')
    assert(await audienceMenu.getByRole('menuitemradio', { name: 'Bạn bè' }).evaluate(option => document.activeElement === option),
      'ArrowDown should move keyboard focus between audience choices')
    await audienceMenu.getByRole('menuitemradio', { name: 'Bạn bè' }).press('Escape')
    assert(await audienceMenu.count() === 0 && await checkinDialog.isVisible(),
      'Escape should dismiss audience menu without leaving the composer')
    await audienceTrigger.click()
    await checkinDialog.getByRole('heading', { name: 'Tạo bài viết' }).click()
    assert(await audienceMenu.count() === 0 && await checkinDialog.isVisible(),
      'Clicking outside audience dropdown should close only the dropdown')
    const modalActions = checkinDialog.locator('.smart-composer-action-icons > button')
    assert(await modalActions.count() === 5
      && await modalActions.evaluateAll(buttons => buttons.every(button => !button.textContent.trim())),
      'Composer must offer five consistent icon-only actions including tagging and feelings')
    assert(await checkinDialog.locator('.smart-composer-actions').evaluate(toolbar => getComputedStyle(toolbar).overflowX === 'visible'),
      'Composer toolbar must not clip its hover tooltips')
    const feelingButton = checkinDialog.getByRole('button', { name: 'Cảm xúc', exact: true })
    await feelingButton.hover()
    await page.waitForFunction(() => {
      const button = document.querySelector('.profile-post-dialog .smart-composer-action-icons button[aria-label="Cảm xúc"]')
      return button && getComputedStyle(button, '::after').opacity === '1'
    })
    assert((await feelingButton.evaluate(button => getComputedStyle(button, '::after').content))
      .includes('Bạn đang cảm thấy thế nào?'), 'Feeling tooltip must describe the icon clearly')
    await feelingButton.click()
    assert(await checkinDialog.locator('.social-feed-checkin-field').count() === 0
      && await checkinDialog.locator('.smart-tag-picker').count() === 0,
      'Opening feelings must hide other tool panels and dismiss an empty check-in')
    const feelingPicker = checkinDialog.locator('.smart-feeling-picker')
    await feelingPicker.getByRole('button', { name: 'vui vẻ', exact: true }).click()
    assert(await feelingPicker.locator('.smart-feeling-selected').count() === 1,
      'Selected feeling must appear as a removable chip')
    await feelingPicker.getByRole('button', { name: 'Bỏ cảm xúc đã chọn' }).click()
    assert(await feelingPicker.count() === 0, 'Removing the feeling must clear the current selection')
    await feelingButton.click()
    await feelingPicker.getByRole('button', { name: 'vui vẻ', exact: true }).click()
    await checkinDialog.getByRole('button', { name: 'Gắn thẻ bạn bè' }).click()
    assert(await feelingPicker.count() === 0 && await checkinDialog.locator('.smart-tag-picker').count() === 1,
      'Choosing tagging must hide the previously selected feeling panel while preserving its value')
    const tagSearch = checkinDialog.getByRole('searchbox', { name: 'Tìm bạn bè để gắn thẻ' })
    await tagSearch.fill('Minh')
    await checkinDialog.locator('.smart-tag-person').filter({ hasText: 'Minh Anh' }).click()
    assert(await checkinDialog.locator('.smart-tag-chip').count() === 1,
      'Tagging must show a removable selected person')
    await checkinDialog.getByRole('button', { name: 'Bỏ gắn thẻ Minh Anh' }).click()
    assert(await checkinDialog.locator('.smart-tag-chip').count() === 0,
      'Tag chip remove must update current selection')
    await checkinDialog.locator('.smart-tag-person').filter({ hasText: 'Minh Anh' }).click()
    await checkinDialog.getByRole('button', { name: 'Nền chữ' }).click()
    assert(await checkinDialog.locator('.smart-tag-picker').count() === 0
      && await feelingPicker.count() === 0
      && await checkinDialog.locator('.feed-background-palette').count() === 1,
      'Opening background options must close tagging and feeling panels')
    await checkinDialog.getByRole('button', { name: 'violet' }).click()
    await checkinDialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
    assert(await checkinDialog.locator('.feed-background-palette').count() === 0
      && await checkinDialog.locator('.smart-tag-picker').count() === 0
      && await locationInput.isVisible(),
      'Opening check-in must close background palette without clearing selected background')
    const publish = checkinDialog.getByRole('button', { name: 'Đăng', exact: true })
    assert(await publish.isDisabled(), 'Missing check-in location must block publishing')
    await locationInput.fill('Hà Nội')
    await checkinDialog.getByRole('button', { name: 'Gắn thẻ bạn bè' }).click()
    assert(await checkinDialog.locator('.social-feed-checkin-field').count() === 0
      && await checkinDialog.locator('.smart-tag-chip').count() === 1,
      'Switching away from check-in must hide its panel while retaining its filled location and tags')
    await checkinDialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
    assert(await locationInput.inputValue() === 'Hà Nội'
      && await checkinDialog.locator('.smart-tag-picker').count() === 0,
      'Reopening check-in must restore the selected location and hide tagging')
    const caption = checkinDialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    await caption.fill('x'.repeat(5000))
    assert(await publish.isDisabled(), 'Location and long caption must respect the server 5000-character limit')
    await caption.fill('Ngày mới')
    await publish.click()
    await checkinDialog.waitFor({ state: 'detached' })
    assert(lastFeedCreated?.content?.startsWith('📍 Hà Nội') && lastFeedCreated.content.includes('👥 Cùng với @minhanh')
      && lastFeedCreated.content.includes('😊 Đang cảm thấy vui vẻ')
      && lastFeedCreated.content.endsWith('Ngày mới') && lastFeedCreated.visibility === 'public'
      && lastFeedCreated.background === 'violet',
      'Selected feeling, friend tags, location and caption must persist in the post payload: ' + JSON.stringify(lastFeedCreated))

    // Published extras must be real interactions, not lines of inert text.
    const postedCard = feed.locator('.feed-post-card').filter({ hasText: 'Ngày mới' }).first()
    await postedCard.waitFor({ state: 'visible' })
    const postExtras = postedCard.locator('.feed-post-extras')
    assert(await postExtras.count() === 1 && !(await postedCard.locator('.feed-post-text, .feed-text-background').innerText()).includes('👥 Cùng với'),
      'Tags/location/feeling should be distinct interactive elements outside caption')
    const locationLink = postExtras.getByRole('link', { name: 'Xem địa điểm Hà Nội trên bản đồ' })
    assert((await locationLink.getAttribute('href')).includes('google.com/maps/search'),
      'Check-in location must open an actual map search')
    await postExtras.getByRole('button', { name: 'Xem cảm xúc vui vẻ' }).click()
    assert(await postExtras.getByRole('status').isVisible(),
      'Mood control must open a useful details disclosure')
    await postExtras.getByRole('button', { name: 'Xem hồ sơ @minhanh' }).click()
    const taggedProfile = page.getByRole('dialog', { name: 'Trang cá nhân người dùng' })
    await taggedProfile.waitFor({ state: 'visible' })
    await taggedProfile.getByRole('heading', { name: 'Minh Anh' }).waitFor({ state: 'visible' })
    assert((await taggedProfile.textContent()).includes('@minhanh'),
      'Tagged friend must open the matching profile')
    await taggedProfile.getByRole('button', { name: 'Quay lại' }).click()
    await taggedProfile.waitFor({ state: 'detached' })

    const postMenu = async card => {
      await card.getByRole('button', { name: 'Tùy chọn bài viết' }).click()
      await page.getByRole('dialog', { name: 'Tùy chọn bài viết' })
        .getByRole('button', { name: 'Chỉnh sửa bài viết' }).click()
      const dialog = page.getByRole('dialog', { name: 'Chỉnh sửa bài viết' })
      await dialog.waitFor({ state: 'visible' })
      return dialog
    }
    const editDialog = await postMenu(postedCard)
    const editCaption = editDialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    assert(await editCaption.inputValue() === 'Ngày mới',
      'Editing must restore the caption separately from metadata in the shared composer')
    assert(await editDialog.locator('.feed-pending-media').count() === 0,
      'Text-only post editor should not invent attachments')
    const editLocation = editDialog.getByRole('textbox', { name: 'Địa điểm check-in' })
    assert(await editLocation.inputValue() === 'Hà Nội',
      'Editing must preload an existing check-in into its real input')
    await editLocation.fill('Hồ Tây')
    await editDialog.getByRole('button', { name: 'Gắn thẻ bạn bè' }).click()
    assert(await editDialog.locator('.smart-tag-chip').count() === 1,
      'Editing must retain selected tagged friends')
    await editDialog.getByRole('button', { name: 'Cảm xúc', exact: true }).click()
    assert((await editDialog.locator('.smart-feeling-selected').innerText()).includes('vui vẻ'),
      'Editing must restore the previous feeling')
    await editDialog.locator('.smart-feeling-options').getByRole('button', { name: 'hạnh phúc', exact: true }).click()
    await editCaption.fill('Ngày mới đã chỉnh sửa')
    rejectNextEdit = true
    await editDialog.getByRole('button', { name: 'Lưu thay đổi' }).click()
    await editDialog.getByRole('alert', { name: '' }).waitFor({ state: 'visible' })
    assert(await editDialog.isVisible() && await editCaption.inputValue() === 'Ngày mới đã chỉnh sửa',
      'Failed PATCH must keep the shared editor open and preserve the draft for retry')
    await editDialog.getByRole('button', { name: 'Lưu thay đổi' }).click()
    await editDialog.waitFor({ state: 'detached' })
    assert(lastFeedEdited?.content?.includes('📍 Hồ Tây')
      && lastFeedEdited.content.includes('👥 Cùng với @minhanh')
      && lastFeedEdited.content.includes('🥰 Đang cảm thấy hạnh phúc')
      && lastFeedEdited.content.endsWith('Ngày mới đã chỉnh sửa')
      && lastFeedEdited.background === 'violet' && lastFeedEdited.visibility === 'public',
      'Editing must PATCH the same post with all saved choices: ' + JSON.stringify(lastFeedEdited))
    const editedCard = feed.locator('.feed-post-card').filter({ hasText: 'Ngày mới đã chỉnh sửa' }).first()
    await editedCard.waitFor({ state: 'visible' })
    assert(await editedCard.locator('.feed-post-extras').getByRole('link', { name: 'Xem địa điểm Hồ Tây trên bản đồ' }).count() === 1
      && await editedCard.locator('.feed-post-extras').getByRole('button', { name: 'Xem cảm xúc hạnh phúc' }).count() === 1,
      'Saved edits must refresh interactive extras on the existing card')
    const cancelDialog = await postMenu(editedCard)
    await cancelDialog.getByRole('textbox', { name: 'Nội dung bài viết' }).fill('Không lưu bản này')
    await cancelDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await cancelDialog.waitFor({ state: 'detached' })
    assert(await editedCard.isVisible() && lastFeedEdited.content.endsWith('Ngày mới đã chỉnh sửa'),
      'Canceling edit must keep the previously published content unchanged')
    await launcher.locator('.social-feed-launcher-prompt').click()
    const unsentDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    await unsentDialog.getByRole('textbox', { name: 'Nội dung bài viết' }).fill('Bản nháp chưa đăng')
    await unsentDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    const discardEditDialog = await postMenu(editedCard)
    await discardEditDialog.getByRole('textbox', { name: 'Nội dung bài viết' }).fill('Bản sửa bỏ dở')
    await discardEditDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await launcher.locator('.social-feed-launcher-prompt').click()
    const restoredDraftDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    const restoredDraftInput = restoredDraftDialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    assert(await restoredDraftInput.inputValue() === 'Bản nháp chưa đăng',
      'Canceling an edit must restore the earlier, unpublished create-post draft')
    await restoredDraftInput.fill('')
    await restoredDraftDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()

    const detailCard = feed.locator('.feed-post-card').filter({ hasText: 'Ngày mới đã chỉnh sửa' }).first()
    await detailCard.getByRole('button', { name: 'Mở bài viết' }).click()
    const detailPage = page.locator('.post-comments-page')
    await detailPage.waitFor({ state: 'visible' })
    assert(await detailPage.locator('.feed-post-extras').getByRole('link', { name: 'Xem địa điểm Hồ Tây trên bản đồ' }).count() === 1
      && await detailPage.locator('.feed-post-extras').getByRole('button', { name: 'Xem hồ sơ @minhanh' }).count() === 1,
      'Post details page must display the same interactive location/tag metadata')
    await detailPage.getByRole('button', { name: 'Tùy chọn bài viết' }).click()
    await page.getByRole('dialog', { name: 'Tùy chọn bài viết' })
      .getByRole('button', { name: 'Chỉnh sửa bài viết' }).click()
    const detailEdit = page.getByRole('dialog', { name: 'Chỉnh sửa bài viết' })
    await detailEdit.waitFor({ state: 'visible' })
    assert(await detailEdit.getByRole('textbox', { name: 'Nội dung bài viết' }).inputValue() === 'Ngày mới đã chỉnh sửa',
      'Editing from the details screen must reuse the same full composer')
    await detailEdit.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await detailPage.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
    await detailPage.waitFor({ state: 'detached' })

    await launcher.getByRole('button', { name: 'Ảnh / Video' }).waitFor()
    await launcher.locator('.social-feed-launcher-prompt').click()
    const standaloneFeelingDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    const friendsAudienceTrigger = standaloneFeelingDialog.getByRole('button', { name: 'Ai có thể xem bài viết' })
    await friendsAudienceTrigger.click()
    await standaloneFeelingDialog.getByRole('menuitemradio', { name: 'Bạn bè' }).click()
    await standaloneFeelingDialog.getByRole('button', { name: 'Cảm xúc', exact: true }).click()
    await standaloneFeelingDialog.locator('.smart-feeling-options')
      .getByRole('button', { name: 'mệt mỏi', exact: true }).click()
    await standaloneFeelingDialog.getByRole('button', { name: 'Đăng', exact: true }).click()
    await standaloneFeelingDialog.waitFor({ state: 'detached' })
    assert(lastFeedCreated?.content === '😴 Đang cảm thấy mệt mỏi' && lastFeedCreated.visibility === 'friends',
      'Audience choice must persist with the post, including a feeling-only post: ' + JSON.stringify(lastFeedCreated))

    await launcher.locator('input[aria-label="Chọn ảnh hoặc video đăng bài"]').setInputFiles({
      name: 'composer-test.png', mimeType: 'image/png',
      buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWlMAAAAASUVORK5CYII=', 'base64'),
    })
    const mediaDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    await mediaDialog.waitFor({ state: 'visible' })
    assert(await mediaDialog.locator('.smart-feeling-selected').count() === 0,
      'Successfully published feeling must reset for a new post')
    await mediaDialog.locator('.feed-pending-media .media-attachments').waitFor({ state: 'visible' })
    assert(presignedUploads > 0, 'Media launcher must select and upload the chosen file')
    await mediaDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()

    // Connection suggestions stay pinned as the main feed scrolls.
    await page.setViewportSize({ width: 1240, height: 640 })
    const railMeasurements = await feed.evaluate(root => {
      const center = root.querySelector('.social-feed-center')
      const rail = root.querySelector('.social-feed-side')
      const feedRect = root.getBoundingClientRect()
      const centerRect = center.getBoundingClientRect()
      const railRect = rail.getBoundingClientRect()
      return { position: getComputedStyle(rail).position, overflowY: getComputedStyle(rail).overflowY,
        railTop: railRect.top, railRight: railRect.right, centerRight: centerRect.right,
        viewportTop: feedRect.top, railClientHeight: rail.clientHeight,
        railScrollHeight: rail.scrollHeight, feedScrollTop: root.scrollTop }
    })
    assert(railMeasurements.position === 'sticky' && railMeasurements.overflowY === 'auto'
      && railMeasurements.railScrollHeight <= railMeasurements.railClientHeight + 1
      && railMeasurements.railClientHeight <= 640 - railMeasurements.viewportTop - 16
      && railMeasurements.centerRight + 8 < railMeasurements.railRight,
      'Connection suggestions must fit beside posts on a compact laptop: ' + JSON.stringify(railMeasurements))
    await feed.evaluate(root => { root.scrollTop = 240 })
    const stickyMeasurement = await feed.evaluate(root => {
      const railRect = root.querySelector('.social-feed-side').getBoundingClientRect()
      return { feedScrollTop: root.scrollTop, railTop: railRect.top, viewportTop: root.getBoundingClientRect().top }
    })
    assert(stickyMeasurement.feedScrollTop >= 200
      && stickyMeasurement.railTop >= stickyMeasurement.viewportTop + 10
      && stickyMeasurement.railTop <= railMeasurements.railTop + 2,
      'Rail should remain visible while feed scrolls: ' + JSON.stringify(stickyMeasurement))
    await feed.evaluate(root => { root.scrollTop = 0 })
    await page.setViewportSize({ width: 1586, height: 992 })

    await feed.getByRole('button', { name: 'Tạo Story mới', exact: true }).click()
    const storyComposer = page.getByRole('dialog', { name: 'Tạo Story' })
    await storyComposer.getByLabel('Chọn ảnh hoặc video cho Story', { exact: true }).setInputFiles({
      name: 'story-test.png', mimeType: 'image/png',
      buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAGUlEQVR4nGMUr9rCQApgIkn1qIZRDUNKAwAUdQFl1VM3GAAAAABJRU5ErkJggg==', 'base64'),
    })
    await storyComposer.waitFor({ state: 'visible' })
    assert(await storyComposer.locator('.smart-story-frame img').isVisible() && !lastStoryCreated,
      'Selecting Story media must show preview without publishing')
    await page.setViewportSize({ width: 390, height: 844 })
    const storyFrame = await storyComposer.locator('.smart-story-frame').boundingBox()
    assert(storyFrame && storyFrame.width <= 391 && storyFrame.x >= 0,
      'Mobile Story preview must fit inside the viewport: ' + JSON.stringify(storyFrame))
    await storyComposer.getByRole('button', { name: 'Đăng Story' }).click()
    await storyComposer.waitFor({ state: 'detached' })
    assert(lastStoryCreated?.attachment?.storageRef?.startsWith('story/1/'),
      'Story must be published only after confirmation')
    await assertLauncherRow('Mobile 390px')
    await feed.locator('.social-feed-launcher-prompt').click()
    const mobilePostDialog = page.getByRole('dialog', { name: 'Tạo bài viết' })
    await mobilePostDialog.waitFor({ state: 'visible' })
    const mobilePostFrame = await mobilePostDialog.boundingBox()
    assert(mobilePostFrame && mobilePostFrame.x >= 0 && mobilePostFrame.x + mobilePostFrame.width <= 391,
      'Mobile composer dialog must fit in the viewport: ' + JSON.stringify(mobilePostFrame))
    await mobilePostDialog.getByRole('button', { name: 'Thêm ảnh hoặc video' }).waitFor()
    await mobilePostDialog.getByRole('button', { name: 'Gắn thẻ bạn bè' }).click()
    assert(await mobilePostDialog.locator('.smart-tag-picker').count() === 1,
      'Mobile tagging panel must open')
    await mobilePostDialog.getByRole('button', { name: 'Cảm xúc', exact: true }).click()
    assert(await mobilePostDialog.locator('.smart-tag-picker').count() === 0
      && await mobilePostDialog.locator('.smart-feeling-picker').count() === 1,
      'Mobile feeling panel must replace the tagging panel')
    await mobilePostDialog.getByRole('button', { name: 'Nền chữ' }).click()
    assert(await mobilePostDialog.locator('.smart-feeling-picker').count() === 0
      && await mobilePostDialog.locator('.feed-background-palette').count() === 1,
      'Mobile background options must replace the feeling panel')
    await mobilePostDialog.getByRole('button', { name: 'Check-in địa điểm' }).click()
    assert(await mobilePostDialog.locator('.feed-background-palette').count() === 0
      && await mobilePostDialog.locator('.social-feed-checkin-field').count() === 1,
      'Mobile check-in must replace the background palette')
    const fileChooserPromise = page.waitForEvent('filechooser')
    await mobilePostDialog.getByRole('button', { name: 'Thêm ảnh hoặc video' }).click()
    const fileChooser = await fileChooserPromise
    await fileChooser.setFiles([])
    assert(await mobilePostDialog.isVisible()
      && await mobilePostDialog.locator('.social-feed-checkin-field').count() === 0
      && await mobilePostDialog.locator('.smart-feeling-picker').count() === 0,
      'Mobile media picker cancellation must leave the composer open with tool panels collapsed')
    const mobileAudienceTrigger = mobilePostDialog.getByRole('button', { name: 'Ai có thể xem bài viết' })
    await mobileAudienceTrigger.click()
    const mobileAudienceMenu = mobilePostDialog.getByRole('menu', { name: 'Ai có thể xem bài viết' })
    const mobileAudienceBounds = await mobileAudienceMenu.boundingBox()
    assert(mobileAudienceBounds && mobileAudienceBounds.x >= 0
      && mobileAudienceBounds.x + mobileAudienceBounds.width <= 391,
      'Audience dropdown must fit completely on mobile 390px: ' + JSON.stringify(mobileAudienceBounds))
    await mobileAudienceMenu.getByRole('menuitemradio', { name: 'Chỉ mình tôi' }).click()
    assert((await mobileAudienceTrigger.textContent()).includes('Chỉ mình tôi'),
      'Mobile audience choice should update without navigating away')
    const mobileCaption = mobilePostDialog.getByRole('textbox', { name: 'Nội dung bài viết' })
    await mobileCaption.fill('Bản nháp trên điện thoại')
    await mobilePostDialog.locator('input[type="file"][aria-label="Chọn ảnh hoặc video cho bài viết"]')
      .evaluate(input => input.dispatchEvent(new Event('cancel', { bubbles: true })))
    assert(await mobilePostDialog.isVisible() && await mobileCaption.inputValue() === 'Bản nháp trên điện thoại',
      'Mobile media picker cancellation must preserve the composer and its draft')
    await mobilePostDialog.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
    await mobilePostDialog.waitFor({ state: 'detached' })

    await page.setViewportSize({ width: 1586, height: 992 })
    await page.getByRole('button', { name: 'Mở thông báo' }).first().click()
    const notificationScreen = page.getByLabel('Màn hình Thông báo')
    await notificationScreen.waitFor({ state: 'visible' })
    await notificationScreen.getByRole('tab', { name: 'Nhắc đến' }).click()
    const taggedAlert = notificationScreen.locator('.np-notification-row').filter({ hasText: 'đã gắn thẻ bạn' })
    await taggedAlert.waitFor({ state: 'visible' })
    await taggedAlert.click()
    await notificationScreen.getByRole('button', { name: 'Mở bài viết được gắn thẻ' }).click()
    await page.waitForURL(url => url.pathname === '/feed/posts/88')
    await page.locator('.post-comments-page').waitFor({ state: 'visible' })
    assert(mentionReadCalls === 1 && incomingMention.readAt,
      'Mentions must be marked read through the backend and navigate to the exact tagged post')

    assert(errors.length === 0, 'Browser must not throw during Smart Composer: ' + JSON.stringify(errors))
    console.log('Smart Composer PASS: tooltips unclipped, tagging + feelings + check-in, media upload, Story preview + publish, mobile layout')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  if (process.argv.includes('--post-only')) {
    await page.setViewportSize({ width: 390, height: 844 })
    await verifyUncroppedFeedImage()
    console.log('Post card PASS: uncropped image on desktop/mobile, single heart, 4 equal actions', JSON.stringify(postGeometry))
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  await feed.getByRole('button', { name: 'Tạo Story mới' }).waitFor()
  await feed.getByRole('button', { name: 'Xem Story của Minh Anh' }).waitFor()
  await feed.getByRole('button', { name: 'Xem Story của Minh Anh' }).click()
  const storyDialog = page.getByRole('dialog', { name: 'Khoảnh khắc của Minh Anh' })
  await storyDialog.waitFor({ state: 'visible' })
  assert(await storyDialog.locator('.story-screen-people').isVisible(), 'S09 story list must be visible on desktop')
  assert(await storyDialog.locator('.story-screen-stage img').isVisible(), 'S09 story media must be visible')
  assert(await storyDialog.locator('.story-screen-insights').isVisible(), 'S09 story action panel must be visible')
  assert(await storyDialog.getByRole('button', { name: 'Xem hồ sơ' }).isVisible(), 'S09 profile action missing')
  const avatarStyle = await storyDialog.locator('.story-screen-person-avatar').first().evaluate(node => ({
    clip: getComputedStyle(node).overflow,
    shape: getComputedStyle(node).borderRadius,
    initials: getComputedStyle(node.querySelector('.avatar-initials')).position,
  }))
  assert(avatarStyle.clip === 'hidden' && avatarStyle.initials === 'absolute',
    'S09 avatar initials must be clipped behind the photo: ' + JSON.stringify(avatarStyle))
  const progress = storyDialog.locator('.story-screen-progress-track > span').first()
  const progressWidth = () => progress.evaluate(node => parseFloat(node.style.width || '0'))
  const firstProgress = await progressWidth()
  await page.waitForTimeout(450)
  const movingProgress = await progressWidth()
  assert(movingProgress > firstProgress, 'Image Story progress must increase while playing')
  await storyDialog.getByRole('button', { name: 'Tạm dừng Story' }).click()
  const pausedProgress = await progressWidth()
  await page.waitForTimeout(350)
  assert(Math.abs(await progressWidth() - pausedProgress) < 1, 'Image Story progress must stop when paused')
  await storyDialog.getByRole('button', { name: 'Tiếp tục Story' }).click()
  await page.waitForTimeout(350)
  assert(await progressWidth() > pausedProgress, 'Image Story progress must resume')

  await storyDialog.getByRole('button', { name: 'Đóng', exact: true }).click()
  await storyDialog.waitFor({ state: 'hidden' })
  if (process.argv.includes('--story-only')) {
    await page.setViewportSize({ width: 390, height: 844 })
    await feed.getByRole('button', { name: 'Xem Story của Minh Anh' }).evaluate(button => button.click())
    await storyDialog.waitFor({ state: 'visible' })
    assert(await storyDialog.locator('.story-screen-stage img').isVisible(), 'S09 mobile media must be visible')
    assert(!(await storyDialog.locator('.story-screen-people').isVisible()), 'S09 mobile people panel must collapse')
    assert(!(await storyDialog.locator('.story-screen-insights').isVisible()), 'S09 mobile insights panel must collapse')
    await storyDialog.waitFor({ state: 'hidden', timeout: 9000 })
    console.log('S09 Story viewer PASS: desktop/mobile, avatar clipping, ticking/pause/resume progress, auto-close after 7s')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  await feed.locator('.social-feed-suggestion-row').first().waitFor({ state: 'visible' })
  mkdirSync('output/playwright/layout', { recursive: true })
  await page.screenshot({ path: 'output/playwright/layout/social-feed-desktop-1586.png' })
  const reactionTestStyle = await page.addStyleTag({ content: '.app-sidebar, .app-sidebar * { pointer-events: none !important }' })
  await feedCards.first().getByRole('button', { name: 'Lưu bài viết' }).click()
  await feedCards.first().getByRole('button', { name: 'Bỏ lưu bài viết' }).waitFor()
  assert(fixturePost.saved, 'Save button must call post save API and update state')

  // Post comments open as a dedicated desktop page, not the legacy modal.
  const feedBeforeDetail = page.url()
  const inlineComments = feedCards.first().locator('.feed-inline-comments')
  const inlineComposer = inlineComments.getByRole('textbox', { name: 'Viết bình luận' })
  assert(await inlineComposer.isVisible() && await inlineComments.locator('.feed-comment-threads').count() === 0,
    'Feed cards must show the direct composer without expanding the comment thread')
  await feedCards.first().getByRole('button', { name: 'Mở bài viết để bình luận' }).click()
  await reactionTestStyle.evaluate(style => style.remove())
  const commentsPage = page.locator('.post-comments-page')
  await commentsPage.waitFor({ state: 'visible' })
  await commentsPage.locator('.post-comments-thread-heading h2').waitFor({ state: 'visible' })
  assert(await commentsPage.getByRole('heading', { name: 'Bài viết của Minh Anh' }).isVisible(),
    'Post dialog should identify the author')
  assert(page.url() === feedBeforeDetail && await commentsPage.evaluate(node => node.matches(':modal')),
    'Opening a post from the feed must not navigate away')
  const commentsActions = commentsPage.locator('.post-comments-post-actions')
  assert(await commentsActions.locator('.feed-like-button').count() === 1
    && await commentsActions.getByRole('button', { name: 'Bình luận' }).count() === 1
    && await commentsActions.getByRole('button', { name: 'Chia sẻ bài viết' }).count() === 1,
    'Post comments must reuse the feed like, comment and share actions')
  const commentsActionGeometry = await commentsActions.evaluate(node => {
    const buttons = [...node.querySelectorAll(':scope > button')]
    const bounds = node.getBoundingClientRect()
    return { display: getComputedStyle(node).display, width: bounds.width,
      buttons: buttons.map(button => button.getBoundingClientRect().width) }
  })
  assert(commentsActionGeometry.display === 'grid'
    && commentsActionGeometry.buttons.length === 3
    && commentsActionGeometry.buttons.every(width => width > 0 && width <= commentsActionGeometry.width / 3 + 3),
    'Post comments actions should fit within their grid: ' + JSON.stringify(commentsActionGeometry))
  const likeAction = commentsActions.locator('.feed-like-button')
  assert(await likeAction.getAttribute('aria-pressed') === 'false'
    && await likeAction.isEnabled(),
    'Post comments like action must expose an interactive pressed state')
  await page.screenshot({ path: 'output/playwright/layout/post-comments-actions.png' })
  await commentsActions.getByRole('button', { name: 'Bình luận' }).click()
  assert(await commentsPage.getByRole('textbox', { name: 'Viết bình luận' }).evaluate(node => node === document.activeElement),
    'Post comments action must focus the existing composer')
  assert((await commentsPage.locator('.post-comments-stats').innerText()).includes('Chia sẻ'),
    'Post comments engagement summary must include the share section without inventing counts')
  assert(await commentsPage.locator('.post-comments-author-avatar').isVisible() &&
    await commentsPage.locator('.post-comments-media img').first().isVisible(),
    'post comments must display post author avatar and media from real post data')
  const detailSpacing = await commentsPage.evaluate(node => {
    const measure = selector => node.querySelector(selector).getBoundingClientRect()
    const media = measure('.post-comments-media img')
    const footer = measure('.post-comments-post-footer')
    const form = measure('.feed-comment-form')
    const composer = measure('.post-comments-composer')
    return { afterMedia: footer.top - media.bottom, afterForm: composer.bottom - form.bottom }
  })
  assert(detailSpacing.afterMedia >= 0 && detailSpacing.afterMedia < 48
    && detailSpacing.afterForm >= 0 && detailSpacing.afterForm < 30,
    'Details should not insert blank space before actions or below the composer: ' + JSON.stringify(detailSpacing))
  assert(await commentsPage.locator('.feed-comment-composer-avatar').isVisible() &&
    await commentsPage.getByRole('button', { name: 'Gửi bình luận' }).isVisible(),
    'post comments must display composer avatar and send icon')
  assert(await commentsPage.getByRole('button', { name: 'Tùy chọn bài viết' }).isVisible(),
    'Post comments post options menu icon missing')
  const commentsSort = commentsPage.getByRole('combobox', { name: 'Sắp xếp bình luận' })
  assert(await commentsSort.isVisible() && await commentsSort.inputValue() === 'newest',
    'Post comments newest comments control missing')
  await commentsSort.selectOption('oldest')
  assert(await commentsSort.inputValue() === 'oldest', 'post comments comment sort should be interactive')
  await commentsSort.selectOption('newest')
  await commentsPage.getByRole('button', { name: 'Tùy chọn bài viết' }).click()
  await page.getByRole('dialog', { name: 'Tùy chọn bài viết' }).waitFor({ state: 'visible' })
  await page.getByRole('button', { name: 'Đóng', exact: true }).first().click()
  await page.getByRole('dialog', { name: 'Tùy chọn bài viết' }).waitFor({ state: 'hidden' })
  assert(await commentsPage.locator('.post-comments-original').isVisible() &&
    await commentsPage.locator('.post-comments-thread').isVisible(),
    'post comments must show original post and comment thread')
  const originalOverflow = await commentsPage.locator('.post-comments-original').evaluate(node => getComputedStyle(node).overflow)
  assert(originalOverflow === 'clip', 'Original post content must not create its own scroll area: ' + originalOverflow)
  await commentsPage.getByRole('textbox', { name: 'Viết bình luận' }).fill('Bình luận kiểm thử trang bài viết')
  await commentsPage.getByRole('button', { name: 'Gửi bình luận' }).click()
  await commentsPage.locator('.feed-comment-threads .feed-comment-bubble').getByText('Bình luận kiểm thử trang bài viết').waitFor()
  assert(commentRequests === 1 && lastCommentPayload?.content === 'Bình luận kiểm thử trang bài viết',
    'post comments comments must be posted through the existing backend API')
  assert(await commentsPage.locator('.feed-comment-row .feed-comment-actions > button').count() >= 2 &&
    await commentsPage.locator('.feed-comment-menu > button').first().isVisible(),
    'post comments comment rows must expose Like, Reply and the three-dot menu')
  await commentsPage.getByRole('button', { name: 'Trả lời Sovo Tester' }).click()
  await commentsPage.getByRole('textbox', { name: 'Phản hồi Sovo Tester' }).fill('Phản hồi bình luận bài viết')
  await commentsPage.getByRole('button', { name: 'Gửi bình luận' }).click()
  await commentsPage.locator('.feed-comment-threads .feed-comment-bubble').getByText('Phản hồi bình luận bài viết').waitFor()
  assert(commentRequests === 2 && lastCommentPayload?.parentId === 501,
    'Replies from post comments must preserve the parent comment ID')
  await page.screenshot({ path: 'output/playwright/layout/social-post-comments-desktop-1586.png' })
  await page.setViewportSize({ width: 768, height: 820 })
  const commentsCompact = await page.evaluate(() => {
    const post = document.querySelector('.post-comments-original')?.getBoundingClientRect()
    const thread = document.querySelector('.post-comments-thread')?.getBoundingClientRect()
    return { overflow: document.documentElement.scrollWidth - innerWidth,
      postBottom: post?.bottom, threadTop: thread?.top }
  })
  assert(commentsCompact.overflow <= 2 && commentsCompact.threadTop >= commentsCompact.postBottom,
    'Compact post comments must stack comments below the post without overflow: ' + JSON.stringify(commentsCompact))
  await page.setViewportSize({ width: 1586, height: 992 })
  if (commentsOnly) {
    console.log('Post comments UI PASS: shared like action, compact actions, composer and responsive layout')
    await browser.close()
    browser = null
    server.kill()
    process.exit(0)
  }
  await commentsPage.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
  await commentsPage.waitFor({ state: 'hidden' })
  await feed.waitFor({ state: 'visible' })
  assert(page.url() === feedBeforeDetail, 'Dismissal must leave the user on the same feed')
  await feed.getByRole('button', { name: 'Đang theo dõi' }).click()
  await feedCards.first().waitFor({ state: 'visible' })
  await page.waitForFunction(() => document.querySelector('.social-feed-filter-options [aria-pressed="true"]')?.textContent?.includes('Đang theo dõi'))
  assert(followingRequests > 0, 'Following tab must request backend scope=following')
  await feed.getByRole('button', { name: 'Mới nhất', exact: true }).click()
  await feed.getByRole('button', { name: 'Dành cho bạn' }).click()
  // After sidebar navigation, the hover flyout can intercept a pointer gesture.
  // The normal pointer flow is exercised by check:smart-composer; trigger the
  // existing React click handler here to test the composer after deep navigation.
  await feed.locator('.social-feed-launcher-prompt').evaluate(button => button.click())
  const composer = page.getByRole('dialog', { name: 'Tạo bài viết' })
  await composer.waitFor({ state: 'visible' })
  await composer.getByRole('textbox', { name: 'Nội dung bài viết' }).fill('Bài đăng thử kiểm tra Social V4')
  await composer.getByRole('button', { name: 'Đăng', exact: true }).click()
  await composer.waitFor({ state: 'hidden' })
  assert(lastFeedCreated?.content === 'Bài đăng thử kiểm tra Social V4',
    'Compose must publish through existing API: ' + JSON.stringify(lastFeedCreated))
  // Media shortcut opens a file picker; the composer appears after a file is chosen.
  await feed.locator('.social-feed-launcher-shortcuts input[type="file"]').setInputFiles({
    name: 'feed-test.png', mimeType: 'image/png',
    buffer: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWlMAAAAASUVORK5CYII=', 'base64'),
  })
  await composer.waitFor({ state: 'visible' })
  await composer.getByRole('button', { name: 'Thêm ảnh hoặc video' }).waitFor()
  await page.getByRole('button', { name: 'Đóng tạo bài viết' }).click()
  await composer.waitFor({ state: 'hidden' })
  await feed.locator('.social-feed-launcher-shortcuts').getByRole('button', { name: 'Check-in' }).click()
  await composer.waitFor({ state: 'visible' })
  await composer.getByRole('textbox', { name: 'Địa điểm check-in' }).fill('Đà Lạt, Việt Nam')
  await composer.getByRole('button', { name: 'Đăng', exact: true }).click()
  await composer.waitFor({ state: 'hidden' })
  assert(lastFeedCreated?.content === '📍 Đà Lạt, Việt Nam',
    'Check-in should save a real location label in the published post content: ' + JSON.stringify(lastFeedCreated))
  await feed.locator('.social-feed-suggestion-row').first().getByRole('button', { name: 'Kết bạn' }).click()
  await page.waitForFunction(() => Array.from(document.querySelectorAll('.social-feed-suggestion-row')).length === 0)
  assert(friendRequestsSent > 0, 'Connection recommendation must use friend request API')
  await sidebar.getByRole('button', { name: 'Tin nhắn', exact: true }).click()
  await page.locator('.modern-messenger').waitFor({ state: 'visible' })

  // Social V4 at compact desktop and original mobile breakpoint.
  await sidebar.getByRole('button', { name: 'Bảng tin' }).click()
  await feed.waitFor({ state: 'visible' })
  await page.setViewportSize({ width: 1000, height: 820 })
  await feed.waitFor({ state: 'visible' })
  const compactFeed = await page.evaluate(() => {
    const center = document.querySelector('.social-feed-center')?.getBoundingClientRect()
    const rail = document.querySelector('.social-feed-side')?.getBoundingClientRect()
    return { overflow: document.documentElement.scrollWidth - innerWidth, centerBottom: center?.bottom, railTop: rail?.top }
  })
  assert(compactFeed.overflow <= 2 && compactFeed.railTop > compactFeed.centerBottom,
    'Compact Social V4 rail should stack without overflow: ' + JSON.stringify(compactFeed))
  await page.setViewportSize({ width: 390, height: 844 })
  await feed.locator('.stories-row .story-card').first().waitFor({ state: 'visible' })
  await feed.locator('.social-feed-launcher-prompt').waitFor({ state: 'visible' })
  await feed.locator('.feed.zalo-feed .post.zalo-post').first().getByRole('button', { name: 'Mở bài viết', exact: true }).click()
  await page.getByRole('dialog', { name: /Bài viết của/ }).waitFor({ state: 'visible' })
  await page.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
  await page.getByRole('dialog', { name: /Bài viết của/ }).waitFor({ state: 'hidden' })
  assert(await feed.locator('.social-feed-side').isHidden(), 'Mobile must not display Social V4 discovery rail')
  const mobileFeedOverflow = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)
  assert(mobileFeedOverflow <= 2, 'Social V4 mobile layout must not overflow: ' + mobileFeedOverflow)
  await page.setViewportSize({ width: 1586, height: 992 })
  await feed.waitFor({ state: 'visible' })

  // Sidebar navigation was simplified: group and call workflows are now covered
  // by the dedicated group/chat/call checks, not the retired hub menu.
  await sidebar.getByRole('button', { name: 'Tin nhắn' }).click()
  await page.locator('.desktop-conversation-rail-entry[title="Minh Anh"]').waitFor({ state: 'visible' })
  await sidebar.getByRole('button', { name: 'Bảng tin' }).click()
  await feed.waitFor({ state: 'visible' })

  // Desktop BA & Modules V3 / 03 · Hồ sơ cá nhân.
  await sidebar.getByRole('button', { name: 'Cá nhân' }).click()
  const profile = page.locator('.profile-page')
  await profile.waitFor({ state: 'visible' })
  await page.locator('.profile-page-post-feed .post').first().waitFor({ state: 'visible' })
  mkdirSync('output/playwright/layout', { recursive: true })
  await page.screenshot({ path: 'output/playwright/layout/profile-page-1586.png' })
  const geometry = await page.evaluate(() => {
    const keys = ['.profile-page-hero', '.profile-page-main', '.profile-page-about', '.profile-page-recent']
    return Object.fromEntries(keys.map(key => {
      const rect = document.querySelector(key)?.getBoundingClientRect()
      return [key, rect ? { x: rect.x, y: rect.y, width: rect.width, height: rect.height } : null]
    }))
  })
  assert(Math.abs(geometry['.profile-page-hero'].x - 107) < 5 &&
    Math.abs(geometry['.profile-page-hero'].y - 108) < 5,
    'Profile hero must match social UI placement: ' + JSON.stringify(geometry))
  assert(Math.abs(geometry['.profile-page-main'].y - 424) < 8 &&
    geometry['.profile-page-about'].x > geometry['.profile-page-main'].x + 400,
    'Profile main/about two-column layout mismatch: ' + JSON.stringify(geometry))
  assert(await profile.getByRole('tab').count() === 4, 'Profile requires 4 Desktop tabs')
  await page.locator('.profile-page-post-feed .post').first().waitFor({ state: 'visible' })
  await profile.getByRole('tab', { name: 'Giới thiệu' }).click()
  assert(await profile.getByText('@soco_user').count() > 0, 'Profile intro should show actual username')
  await profile.getByRole('tab', { name: 'Bạn bè' }).click()
  await profile.getByRole('tab', { name: 'Ảnh & video' }).click()
  assert(await page.locator('.profile-page-media-item').count() === 1, 'Profile media tab must use actual loaded post attachments')
  await page.locator('.profile-page-media-item').first().click()
  await page.getByRole('dialog', { name: /Bài viết của/ }).waitFor()
  await page.getByRole('button', { name: 'Đóng chi tiết bài viết' }).click()
  await profile.getByRole('tab', { name: 'Bài viết' }).click()
  // The desktop profile editor opens as a full page, not a drawer.
  await profile.getByRole('button', { name: 'Chỉnh sửa hồ sơ' }).click()
  const editor = page.locator('.profile-editor-page')
  await editor.waitFor({ state: 'visible' })
  assert(await page.getByRole('dialog', { name: 'Chỉnh sửa hồ sơ' }).count() === 0, 'Profile editor must replace the former modal')
  const editGeometry = await page.evaluate(() => {
    const selectors = ['.profile-editor-form-card', '.profile-editor-preview-card', '.profile-editor-privacy-card']
    return Object.fromEntries(selectors.map(key => {
      const rect = document.querySelector(key)?.getBoundingClientRect()
      return [key, rect ? {x:rect.x,y:rect.y,width:rect.width,height:rect.height} : null]
    }))
  })
  assert(Math.abs(editGeometry['.profile-editor-form-card'].x - 108) < 5 &&
    Math.abs(editGeometry['.profile-editor-form-card'].y - 111) < 5 &&
    Math.abs(editGeometry['.profile-editor-preview-card'].x - 1105) < 8 &&
    Math.abs(editGeometry['.profile-editor-privacy-card'].y - 563) < 6,
    'Profile editor card positions should match Desktop frame: ' + JSON.stringify(editGeometry))
  mkdirSync('output/playwright/layout', { recursive: true })
  await page.screenshot({ path: 'output/playwright/layout/profile-editor-desktop.png' })
  await editor.getByRole('textbox', { name: 'Tên hiển thị' }).fill('Bản nháp cần hủy')
  await editor.getByRole('textbox', { name: 'Tiểu sử' }).fill('Giới thiệu đang thử')
  await editor.getByRole('textbox', { name: 'Thành phố' }).fill('Đà Nẵng')
  await editor.locator('.profile-editor-preview-name').getByText('Bản nháp cần hủy').waitFor()
  await editor.getByRole('button', { name: 'Hủy thay đổi' }).click()
  await profile.waitFor({ state: 'visible' })
  assert(profileUpdatePayload === null, 'Discard must not save unsaved identity fields')
  await profile.getByRole('button', { name: 'Chỉnh sửa hồ sơ' }).click()
  await editor.waitFor({ state: 'visible' })
  assert(await editor.getByRole('textbox', { name: 'Tên hiển thị' }).inputValue() === 'Sovo Tester', 'Cancel must restore saved display name')
  assert(await editor.getByRole('textbox', { name: 'Tiểu sử' }).inputValue() === '', 'Cancel must reset unsaved bio')
  await editor.getByRole('switch', { name: 'Tìm theo tên hiển thị' }).click()
  await page.waitForFunction(() => Array.from(document.querySelectorAll('.profile-editor-privacy-row button')).some(button =>
    button.getAttribute('aria-label') === 'Tìm theo tên hiển thị' && button.getAttribute('aria-checked') === 'false'))
  assert(storedPrivacy.searchableByName === false, 'Privacy switch must persist its own backend setting')
  await editor.getByRole('textbox', { name: 'Tên hiển thị' }).fill('Sovo Test Mới')
  await editor.getByRole('textbox', { name: 'Tiểu sử' }).fill('Yêu công nghệ, du lịch và những câu chuyện đẹp')
  await editor.getByRole('textbox', { name: 'Thành phố' }).fill('Hà Nội, Việt Nam')
  await editor.locator('.profile-editor-preview-about').getByText('Hà Nội, Việt Nam').waitFor()
  await editor.getByRole('button', { name: 'Lưu hồ sơ' }).click()
  await profile.waitFor({ state: 'visible' })
  assert(profileUpdatePayload?.bio === 'Yêu công nghệ, du lịch và những câu chuyện đẹp' &&
    profileUpdatePayload?.city === 'Hà Nội, Việt Nam' && profileUpdatePayload?.displayName === 'Sovo Test Mới',
    'Profile editor must save display name, bio and city through /api/profile: ' + JSON.stringify(profileUpdatePayload))
  await profile.getByText('Hà Nội, Việt Nam').first().waitFor()
  assert(await profile.getByText('Yêu công nghệ, du lịch và những câu chuyện đẹp').count() > 0, 'Saved bio should appear on profile')

  await sidebar.getByRole('button', { name: 'Cài đặt' }).click()
  const workspace = page.locator('.settings-workspace')
  await workspace.waitFor({ state: 'visible' })
  assert(await workspace.getByRole('button', { name: 'Quyền riêng tư' }).getAttribute('aria-current') === 'page',
    'Desktop settings must open on the privacy section')
  const settingsGeometry = await page.evaluate(() => {
    const menu = document.querySelector('.settings-workspace-menu')?.getBoundingClientRect()
    const panel = document.querySelector('.settings-workspace-panel')?.getBoundingClientRect()
    return { menuRight: menu?.right, panelLeft: panel?.left, panelWidth: panel?.width }
  })
  assert(settingsGeometry.panelLeft > settingsGeometry.menuRight && settingsGeometry.panelWidth > 400,
    'Settings must show two readable columns: ' + JSON.stringify(settingsGeometry))
  await page.screenshot({ path: 'output/playwright/layout/settings-desktop.png' })
  const nameAudience = workspace.getByRole('combobox', { name: 'Ai tìm bằng tên hiển thị?' })
  assert(await nameAudience.inputValue() === 'private', 'Previously saved privacy must appear in settings')
  await nameAudience.selectOption('everyone')
  assert(storedPrivacy.searchableByName === false, 'Privacy draft must not save before confirmation')
  await workspace.getByRole('button', { name: 'Hủy', exact: true }).click()
  assert(await nameAudience.inputValue() === 'private', 'Cancel must restore saved privacy')
  await nameAudience.selectOption('everyone')
  await Promise.all([
    page.waitForResponse(response => response.url().endsWith('/api/privacy') && response.request().method() === 'PUT'),
    workspace.getByRole('button', { name: 'Lưu thay đổi' }).click(),
  ])
  await workspace.locator('.settings-workspace-save:disabled').waitFor()
  assert(storedPrivacy.searchableByName === true, 'Save changes must persist privacy through /api/privacy')
  await workspace.getByRole('button', { name: 'Ngôn ngữ & dịch AI' }).click()
  await workspace.locator('.app-locale-row').click()
  await page.locator('.locale-picker-overlay').waitFor({ state: 'visible' })
  await page.locator('.locale-picker-sheet header button').click()
  await workspace.getByRole('button', { name: 'Thông tin tài khoản' }).click()
  await workspace.getByRole('button', { name: 'Chỉnh sửa hồ sơ' }).click()
  await editor.waitFor({ state: 'visible' })
  await page.setViewportSize({ width: 1000, height: 820 })
  await editor.waitFor({ state: 'visible' })
  const editResponsive = await page.evaluate(() => {
    const form = document.querySelector('.profile-editor-form-card')?.getBoundingClientRect()
    const preview = document.querySelector('.profile-editor-preview-card')?.getBoundingClientRect()
    const side = document.querySelector('.profile-editor-side')?.getBoundingClientRect()
    const grid = document.querySelector('.profile-editor-page')
    const style = grid && getComputedStyle(grid)
    return { overflow: document.documentElement.scrollWidth - window.innerWidth,
      formTop: form?.top, formHeight: form?.height, formBottom: form?.bottom,
      previewTop: preview?.top, sideTop: side?.top, sideHeight: side?.height,
      gridColumns: style?.gridTemplateColumns, gridRows: style?.gridTemplateRows, gap: style?.gap }
  })
  assert(editResponsive.overflow <= 2 && editResponsive.previewTop > editResponsive.formBottom,
    'Profile editor should stack cards with no horizontal overflow at 1000px: ' + JSON.stringify(editResponsive))
  await page.setViewportSize({ width: 1586, height: 992 })
  await editor.getByRole('button', { name: 'Hủy thay đổi' }).click()
  await sidebar.getByRole('button', { name: 'Cá nhân' }).click()
  await profile.waitFor({ state: 'visible' })
  await page.setViewportSize({ width: 1000, height: 820 })
  await profile.waitFor({ state: 'visible' })
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
  assert(overflow <= 2, 'Responsive profile causes horizontal overflow at 1000px: ' + overflow)
  await page.setViewportSize({ width: 390, height: 844 })
  await page.locator('.profile-view').waitFor({ state: 'visible' })
  assert(await page.locator('.profile-page').count() === 0, 'Mobile must keep existing profile layout')
  await page.getByRole('button', { name: 'Mở trang cá nhân' }).click()
  await page.getByRole('button', { name: 'Chỉnh sửa', exact: true }).click()
  await page.getByRole('dialog', { name: 'Chỉnh sửa hồ sơ' }).waitFor({ state: 'visible' })
  await page.getByRole('button', { name: 'Đóng chỉnh sửa hồ sơ' }).click()
  await page.setViewportSize({ width: 1586, height: 992 })
  await profile.waitFor({ state: 'visible' })
  assert(errors.length === 0, 'Uncaught JS errors: ' + errors.join('; '))
  console.log('PASS: Post comments frame, icons/actions, comments/sorting/replies, responsive, social UI groups/calls/chat, profile, full-page profile editor, privacy, save bio/city')
} catch (error) {
  console.error(error)
  process.exitCode = 1
} finally {
  if (browser) await browser.close()
  server.kill('SIGTERM')
}