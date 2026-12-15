import { chromium } from 'playwright'

const origin = process.argv[2] || 'http://127.0.0.1:5189'
const browser = await chromium.launch()
try {
  const page = await browser.newPage({
    locale: 'vi-VN',
    viewport: { width: 390, height: 844 },
  })
  page.setDefaultTimeout(30_000)
  // Include the original startup error even if Flutter never creates a view.
  const error = new Promise((_, reject) => page.on('pageerror', reject))
  await Promise.race([error, runSmoke(page)])
  console.log('PASS: Flutter login, demo entry, compact search open and close')
} finally {
  await browser.close()
}

async function runSmoke(page) {
  await page.goto(origin)
  // CanvasKit exposes its accessible controls after keyboard activation.
  await page.locator('flt-semantics-placeholder').press('Enter')
  const button = name => page.getByRole('button', { name, exact: true })
  await button('Xem bản demo').click()
  const team = page.getByRole('button', { name: /^Sovo Design Team/ })
  const field = page.getByRole('textbox')
  const open = button('Tìm kiếm người quen, hội thoại...')
  const close = button('Đóng')
  await team.waitFor()
  await open.click()
  await close.waitFor()
  await open.waitFor({ state: 'hidden' })
  await field.fill('Alex')
  await team.waitFor({ state: 'hidden' })
  await close.click()
  await field.waitFor({ state: 'hidden' })
  await open.waitFor()
  await team.waitFor()
}
