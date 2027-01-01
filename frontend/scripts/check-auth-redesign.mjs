import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { dirname, resolve } from 'node:path'
import { mkdir } from 'node:fs/promises'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const output = resolve(root, 'output')
// The browser gate uses only its local fixture, even on a configured workstation.
process.env.VITE_API_URL = 'http://localhost:8080'
process.env.VITE_API_PROXY = '0'
process.env.CHATNET_API_PROXY_TARGET = ''
const server = await createServer({
  root, configFile: resolve(root, 'vite.config.ts'), logLevel: 'error',
  server: { host: '127.0.0.1', port: 0, strictPort: false },
})
let browser
try {
  await mkdir(output, { recursive: true })
  await server.listen()
  const origin = 'http://127.0.0.1:' + server.httpServer.address().port
  browser = await chromium.launch({ channel: 'chrome', headless: true })
  const newFixtureContext = async (options) => {
    const fixture = await browser.newContext(options)
    // Specific mocked API routes are installed after this catch-all.
    await fixture.route('**/*', route =>
      new URL(route.request().url()).origin === origin
        ? route.continue()
        : route.abort('blockedbyclient'))
    return fixture
  }
  const context = await newFixtureContext({ locale: 'vi-VN', serviceWorkers: 'block' })
  const requests = []
  const session = {
    token: 'test.' + Buffer.from(JSON.stringify({ exp: 4102444800 })).toString('base64url') + '.signed',
    refreshToken: 'r'.repeat(43),
    sessionId: 'auth-flow-test',
    user: { id: 171, email: 'hello@example.com', username: 'hello', displayName: 'Hello' },
  }
  await context.route('http://localhost:8080/**', async route => {
    const request = route.request()
    const path = new URL(request.url()).pathname
    const json = (data, status = 200) => route.fulfill({
      status, contentType: 'application/json',
      headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' },
      body: JSON.stringify(data),
    })
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' } })
    if (path === '/api/auth/email/start') {
      requests.push({ path, data: request.postDataJSON() })
      return json({ verificationToken: 'mock-token-1234567890', emailMasked: 'h***@example.com', expiresInSeconds: 600 }, 202)
    }
    if (path === '/api/auth/email/verify') {
      requests.push({ path, data: request.postDataJSON() })
      return request.postDataJSON().code === '654321'
        ? json(session) : json({ error: 'Mã xác minh không đúng' }, 401)
    }
    if (path === '/api/auth/email/resend') return json({ verificationToken: 'mock-token-1234567890', emailMasked: 'h***@example.com', expiresInSeconds: 600 })
    if (path === '/api/events') return route.fulfill({ contentType: 'text/event-stream', headers: { 'access-control-allow-origin': '*' }, body: ': connected\n\n' })
    if (path === '/api/preferences') return json({ appLocale: 'auto', targetLanguage: 'en', autoTranslate: false })
    return json([])
  })
  const page = await context.newPage()
  const jsErrors = []
  page.on('pageerror', error => jsErrors.push(error.message))
  await page.setViewportSize({ width: 1124, height: 704 })
  await page.goto(origin, { waitUntil: 'domcontentloaded', timeout: 120000 })
  await page.emulateMedia({ reducedMotion: 'no-preference' })
  await page.getByRole('heading', { name: /Chào mừng trở lại/ }).waitFor()
  const aurora = page.locator('.auth-layout--login .auth-orb--blue')
  assert.equal(await aurora.evaluate(el => getComputedStyle(el).animationName), 'soco-aurora-drift')
  assert.equal(await aurora.evaluate(el => getComputedStyle(el).animationIterationCount), '1')
  await page.emulateMedia({ reducedMotion: 'reduce' })
  assert.equal(await aurora.evaluate(el => getComputedStyle(el).animationName), 'none')
  console.log('PASS aurora: one pass, disabled by reduced motion')
  assert.ok(await page.locator('.auth-hero').isVisible())
  assert.ok(await page.getByRole('dialog', { name: 'Đăng nhập' }).isVisible())
  assert.equal(await page.locator('input[type="password"], .auth-google-btn').count(), 0)
  assert.equal(await page.locator('meta[property="og:site_name"]').getAttribute('content'), 'Sovo')
  await page.screenshot({ path: resolve(output, 'auth-login-desktop.png') })
  await page.getByLabel('Email', { exact: true }).fill('hello@example.com')
  await page.getByRole('button', { name: 'Gửi mã OTP' }).click()
  await page.getByRole('heading', { name: 'Xác thực email' }).waitFor()
  await page.getByLabel('Nhập mã xác minh 6 chữ số').fill('123456')
  await page.getByRole('button', { name: 'Xác minh và tiếp tục' }).click()
  await page.getByRole('alert').getByText('Mã xác minh không đúng').waitFor()
  await page.getByLabel('Nhập mã xác minh 6 chữ số').fill('654321')
  await page.getByRole('button', { name: 'Xác minh và tiếp tục' }).click()
  await page.locator('.auth-layout').waitFor({ state: 'detached' })
  assert.ok(requests.some(request => request.path === '/api/auth/email/start' && request.data.email === 'hello@example.com'))
  assert.ok(requests.some(request => request.path === '/api/auth/email/verify' && request.data.code === '654321'))
  console.log('PASS đăng nhập bằng mã: lỗi, xác minh, phiên đăng nhập')

  const contextSignup = await newFixtureContext({ locale: 'vi-VN', serviceWorkers: 'block', viewport: { width: 1124, height: 704 } })
  await contextSignup.route('http://localhost:8080/**', async route => {
    const request = route.request()
    const path = new URL(request.url()).pathname
    const json = (data, status = 200) => route.fulfill({ status, contentType: 'application/json', headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' }, body: JSON.stringify(data) })
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' } })
    if (path === '/api/auth/email/start') {
      requests.push({ path, data: request.postDataJSON() })
      return json({ verificationToken: 'mock-token-1234567890', emailMasked: 'h***@example.com', expiresInSeconds: 600 }, 202)
    }
    if (path === '/api/auth/email/verify') {
      requests.push({ path, data: request.postDataJSON() })
      return request.postDataJSON().code === '654321' ? json(session) : json({ error: 'Mã xác minh không đúng' }, 401)
    }
    if (path === '/api/auth/email/resend') {
      requests.push({ path })
      return json({ verificationToken: 'mock-token-1234567890', emailMasked: 'h***@example.com', expiresInSeconds: 600 })
    }
    if (path === '/api/events') return route.fulfill({ contentType: 'text/event-stream', headers: { 'access-control-allow-origin': '*' }, body: ': connected\n\n' })
    if (path === '/api/preferences' && request.method() === 'PUT') {
      requests.push({ path, data: request.postDataJSON() })
      return json(request.postDataJSON())
    }
    if (path === '/api/preferences') return json({ appLocale: 'en', targetLanguage: 'en', autoTranslate: false })
    return json([])
  })
  const signup = await contextSignup.newPage()
  signup.on('pageerror', error => jsErrors.push(error.message))
  await signup.goto(origin, { waitUntil: 'domcontentloaded', timeout: 120000 })
  await signup.getByRole('button', { name: 'Tạo tài khoản', exact: true }).click()
  await signup.getByLabel('Email', { exact: true }).fill('hello@example.com')
  await signup.getByRole('button', { name: 'Gửi mã xác minh' }).click()
  await signup.getByRole('heading', { name: 'Xác thực email' }).waitFor()
  await signup.getByLabel('Nhập mã xác minh 6 chữ số').fill('123456')
  await signup.getByRole('button', { name: 'Xác minh và tiếp tục' }).click()
  await signup.getByRole('alert').getByText('Mã xác minh không đúng').waitFor()
  await Promise.all([
    signup.waitForResponse(response => response.url().endsWith('/api/auth/email/resend')),
    signup.getByRole('button', { name: /Gửi lại/ }).click(),
  ])
  await signup.getByLabel('Nhập mã xác minh 6 chữ số').fill('654321')
  await signup.screenshot({ path: resolve(output, 'auth-otp-desktop.png') })
  await signup.getByRole('button', { name: 'Xác minh và tiếp tục' }).click()
  await signup.getByRole('heading', { name: 'Thiết lập ban đầu' }).waitFor()
  await signup.getByRole('group', { name: 'Chọn ngôn ngữ' }).getByText('Tiếng Việt', { exact: true }).click()
  await signup.getByRole('button', { name: 'Tiếp tục' }).click()
  await signup.getByRole('heading', { name: 'Không bỏ lỡ cuộc trò chuyện' }).waitFor()
  await signup.getByRole('button', { name: 'Tiếp tục' }).click()
  await signup.getByRole('heading', { name: 'Quyền thiết bị' }).waitFor()
  await signup.screenshot({ path: resolve(output, 'auth-setup-desktop.png') })
  await signup.getByRole('button', { name: 'Hoàn tất thiết lập' }).click()
  await signup.locator('.auth-layout').waitFor({ state: 'detached' })
  const setupComplete = await signup.evaluate(() => localStorage.getItem('chatnet-setup-complete:171'))
  assert.equal(setupComplete, '1')
  await signup.waitForFunction(() => localStorage.getItem('chatnet-setup-locale:171') === null)
  assert.ok(requests.some(request => request.path === '/api/preferences' && request.data?.appLocale === 'vi' && request.data.targetLanguage === 'en'), 'Setup language must sync to preferences API')
  assert.equal(await signup.evaluate(() => localStorage.getItem('chatnet-app-locale')), 'vi')
  console.log('PASS OTP: lỗi, gửi lại, xác minh, thiết lập ba bước, đồng bộ ngôn ngữ')

  const mobileContext = await newFixtureContext({ locale: 'vi-VN', serviceWorkers: 'block', viewport: { width: 320, height: 568 } })
  // Mobile previews opened via http://192.168.x.x are not secure contexts:
  // randomUUID is absent, but getRandomValues is still available.
  await mobileContext.addInitScript(() => {
    Object.defineProperty(Crypto.prototype, 'randomUUID', { configurable: true, value: undefined })
  })
  await mobileContext.route('http://localhost:8080/**', async (route) => {
    const request = route.request()
    const path = new URL(request.url()).pathname
    const json = (data, status = 200) => route.fulfill({
      status, contentType: 'application/json',
      headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' },
      body: JSON.stringify(data),
    })
    if (request.method() === 'OPTIONS') {
      return route.fulfill({ status: 204, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' } })
    }
    if (path === '/api/auth/email/start') {
      return json({ verificationToken: 'mobile-otp-token', emailMasked: 'h***@example.com', expiresInSeconds: 600 }, 202)
    }
    if (path === '/api/auth/email/verify') {
      return request.postDataJSON().code === '654321' ? json(session) : json({ error: 'invalid otp' }, 401)
    }
    if (path === '/api/events') return route.fulfill({ contentType: 'text/event-stream', headers: { 'access-control-allow-origin': '*' }, body: ': connected\\n\\n' })
    if (path === '/api/preferences') return json({ appLocale: 'auto', targetLanguage: 'en', autoTranslate: false })
    return json([])
  })
  const mobile = await mobileContext.newPage()
  mobile.on('pageerror', error => jsErrors.push(error.message))
  await mobile.goto(origin, { waitUntil: 'domcontentloaded', timeout: 120000 })
  await mobile.getByRole('dialog', { name: 'Đăng nhập' }).waitFor({ state: 'visible' })
  await mobile.getByRole('heading', { name: 'Chào mừng trở lại' }).waitFor({ state: 'visible' })
  assert.ok(await mobile.locator('dialog').evaluate(el => el.scrollHeight <= el.clientHeight + 1),
    'The initial 320px login dialog should fit without scrolling')
  assert.ok(await mobile.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await mobile.screenshot({ path: resolve(output, 'auth-login-mobile.png'), fullPage: true })
  console.log('PASS responsive 320px; no horizontal overflow')
  assert.equal(await mobile.evaluate(() => typeof crypto.randomUUID), 'undefined', 'The mobile HTTP/LAN regression must disable secure-context UUID')
  assert.equal(await mobile.evaluate(() => typeof crypto.getRandomValues), 'function', 'Secure random bytes remain supported on HTTP/LAN')
  await mobile.getByRole('button', { name: 'Đóng hộp thoại' }).click()
  await mobile.getByRole('button', { name: 'Đăng nhập', exact: true }).click()
  await mobile.getByRole('dialog', { name: 'Đăng nhập' }).waitFor()
  await mobile.getByLabel('Email', { exact: true }).fill('hello@example.com')
  await mobile.getByRole('button', { name: 'Gửi mã OTP' }).click()
  await mobile.getByRole('heading', { name: 'Xác thực email' }).waitFor()
  await mobile.getByLabel('Nhập mã xác minh 6 chữ số').fill('654321')
  await mobile.getByRole('button', { name: 'Xác minh và tiếp tục' }).click()
  await mobile.locator('.auth-layout').waitFor({ state: 'detached', timeout: 7000 })
  const mobileSession = await mobile.evaluate(() => JSON.parse(localStorage.getItem('chatnet-session') || 'null'))
  assert.equal(mobileSession.user.id, session.user.id)
  assert.ok(mobileSession.sessionId && mobileSession.sessionId !== session.sessionId,
    'HTTP/LAN OTP login must create a fresh session ID without randomUUID')
  console.log('PASS mobile HTTP/LAN OTP verification without crypto.randomUUID')
  const failingContext = await newFixtureContext({ locale: 'vi-VN', serviceWorkers: 'block' })
  await failingContext.route('http://localhost:8080/**', async (route) => {
    if (route.request().method() === 'OPTIONS') {
      return route.fulfill({ status: 204, headers: {
        'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*',
      } })
    }
    await route.fulfill({ status: 503, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' },
      body: JSON.stringify({ error: 'Dịch vụ gửi mã OTP chưa được cấu hình. Vui lòng liên hệ quản trị viên.' }) })
  })
  const failing = await failingContext.newPage()
  failing.on('pageerror', (error) => jsErrors.push(error.message))
  await failing.goto(origin, { waitUntil: 'domcontentloaded', timeout: 120000 })
  await failing.getByLabel('Email', { exact: true }).fill('hello@example.com')
  await failing.getByRole('button', { name: 'Gửi mã OTP' }).click()
  await failing.getByRole('alert').getByText(/Dịch vụ gửi mã OTP chưa được cấu hình/).waitFor()
  assert.equal(await failing.getByRole('heading', { name: /Chào mừng trở lại/ }).count(), 1)
  console.log('PASS OTP provider failure: explicit error, form preserved')
  assert.deepEqual(jsErrors, [], 'unexpected browser JS errors')
} finally {
  await browser?.close()
  await server.close()
}
