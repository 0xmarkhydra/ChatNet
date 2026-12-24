// Run from frontend with Playwright installed. No account or live API is used.
// Set PASSPORT_SHOTS to a directory to save a picture of each step.
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const fixture = `
import React from 'react'
import { createRoot } from 'react-dom/client'
import JourneyPassportBook from '/src/features/profile/components/JourneyPassportBook'
import { UiLocaleContext } from '/src/shared/i18n/locale'
import '/src/styles/sovo-tokens.css'
import '/src/styles/tailwind.css'
import '/src/styles/styles.css'
import '/src/styles/mobile.css'
import '/src/styles/soco-theme.css'
import '/src/styles/soco-screens.css'
const names = [['01','Hà Nội'],['46','Huế'],['48','Đà Nẵng'],['68','Lâm Đồng'],['56','Khánh Hòa'],['22','Quảng Ninh'],['79','Thành phố Hồ Chí Minh']]
const day = i => '2026-0' + (i + 1) + '-12T00:00:00Z'
const passport = {
  data:{geographyStatus:'ready',visibility:'private',provincesVisited:7,provincesTotal:34,countriesCount:3,
    provinces:names.map(([code],i)=>({code,firstVisitedAt:day(i)})),
    countries:['VN','JP','KR'].map((code,i)=>({code,firstVisitedAt:day(i)}))},
  catalog:{provinces:names.map(([code,name])=>({code,name}))},
}
const locale = new URLSearchParams(location.search).get('locale') ?? 'vi'
createRoot(document.getElementById('root')).render(React.createElement(UiLocaleContext.Provider,{value:{locale}},
  React.createElement(JourneyPassportBook,{passport,username:'minhanh',onCheckIn:()=>document.body.dataset.checkin='yes',onPlaces:()=>{}})))
`
const server = await createServer({
  root: fileURLToPath(new URL('../', import.meta.url)),
  server: { host: '127.0.0.1', port: 0, strictPort: false, open: false },
  plugins: [{ name: 'passport-fixture', transformIndexHtml: { order: 'pre', handler: () =>
    '<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><main id="root" class="@container min-w-0"></main><script type="module">' + fixture + '</script>' } }],
})
const shots = process.env.PASSPORT_SHOTS
let browser
try {
  await server.listen()
  browser = await chromium.launch({ headless: true })
  await Promise.all([375, 1280].map(async width => {
    const page = await browser.newPage({ viewport: { width, height: width < 700 ? 812 : 800 } })
    const errors = []
    page.on('pageerror', error => errors.push(error.message))
    page.setDefaultTimeout(60000)
    const shot = name => shots && page.screenshot({ path: `${shots}/${width}-${name}.png`, clip: { x: 0, y: 0, width, height: 760 } })
    await page.goto(server.resolvedUrls.local[0])
    const cover = page.getByRole('button', { name: 'Mở hộ chiếu', exact: true })
    await cover.waitFor()
    await shot('01-closed')
    const box = await cover.boundingBox()
    const middle = { x: box.x + box.width / 2, y: box.y + box.height / 2 }

    // Dragging the closed book turns it; letting go brings it back without opening it.
    await page.mouse.move(middle.x, middle.y)
    await page.mouse.down()
    await page.mouse.move(middle.x + 70, middle.y + 45, { steps: 6 })
    await shot('02-tumble')
    await page.mouse.up()
    await page.waitForTimeout(1100)
    const home = await cover.boundingBox()
    assert.ok(Math.abs(home.width - box.width) < 1.5, 'the closed book returns to its place')

    await cover.click()
    for (const [name, wait] of [['03-open-a', 380], ['04-open-b', 120], ['05-open-c', 120]]) { await page.waitForTimeout(wait); await shot(name) }
    await page.locator('dl').first().waitFor()
    await page.waitForTimeout(700)
    await shot('06-first-spread')

    // A short drag falls back, a long drag turns the page.
    const status = page.locator('[aria-live=polite]').first()
    const before = await status.textContent()
    const drag = async distance => {
      await page.mouse.move(middle.x + width * 0.1, middle.y)
      await page.mouse.down()
      await page.mouse.move(middle.x + width * 0.1 - distance, middle.y, { steps: 12 })
      await page.waitForTimeout(120)
      await shot(`07-drag-${distance}`)
      await page.mouse.up()
      await page.waitForTimeout(1200)
    }
    await drag(60)
    assert.equal(await status.textContent(), before, 'a short drag keeps the page')
    await drag(width < 700 ? 290 : 420)
    assert.notEqual(await status.textContent(), before, 'a long drag turns the page')

    const next = page.getByRole('button', { name: 'Trang sau' })
    let turns = 0
    do {
      await next.click()
      await page.waitForTimeout(430)
      await shot(`08-turn-${turns}-mid`)
      await page.waitForTimeout(1000)
      await shot(`08-turn-${turns}-over`)
      await page.waitForTimeout(1000)
      await shot(`08-turn-${turns}-rest`)
      turns++
    } while (!await cover.isVisible() && turns < 20)
    assert.ok(turns < 20)
    // The closed book turned itself over to the front cover, in its first place.
    assert.ok(Math.abs((await cover.boundingBox()).x - box.x) < 1.5)
    for (const [region, name] of [['Miền Nam', 'Cần Thơ'], ['Miền Bắc', 'Quảng Ninh']]) {
      await page.getByRole('button', { name: 'Đổi mẫu hộ chiếu' }).click()
      await page.getByRole('button', { name: region, exact: true }).click()
      await page.waitForTimeout(500)
      await shot(`09-designs-${region === 'Miền Nam' ? 'south' : 'north'}`)
      await page.getByRole('dialog').getByRole('button', { name }).click()
      await page.getByRole('dialog').waitFor({ state: 'detached' })
      await page.waitForTimeout(300)
      await shot(`09-${region === 'Miền Nam' ? 'south' : 'north'}-front`)
      await page.mouse.move(middle.x, middle.y)
      await page.mouse.down()
      await page.mouse.move(middle.x + 240, middle.y + 20, { steps: 8 })
      await shot(`09-${region === 'Miền Nam' ? 'south' : 'north'}-back`)
      await page.mouse.up()
      await page.waitForTimeout(1100)
    }
    for (const name of ['Vải', 'Nhựa']) { await page.getByRole('button', { name, exact: true }).click(); await shot(`09-${name === 'Vải' ? 'fabric' : 'plastic'}`) }
    while (!await page.getByText('Điểm đến tiếp theo là đâu?').isVisible()) { await next.click(); await page.waitForTimeout(1100) }
    await page.getByRole('button', { name: 'Check-in' }).first().click()
    assert.equal(await page.getAttribute('body', 'data-checkin'), 'yes')
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)

    // Reduced motion changes pages at once.
    await page.emulateMedia({ reducedMotion: 'reduce' })
    await page.keyboard.press('ArrowLeft')
    assert.equal(await page.locator('[inert]').count(), 0)
    assert.deepEqual(errors, [])
    console.log('PASS', width, 'px — tumble, open, drag back, drag over, all pages, close, reopen, reduced motion')
    await page.close()
  }))
} finally {
  await browser?.close()
  await server.close()
}
