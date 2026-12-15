import assert from 'node:assert/strict'
import { chromium } from 'playwright'
import { createServer } from 'vite'
import { fileURLToPath } from 'node:url'
export async function checkSidebarLayout() {
  const server = await createServer({ root: fileURLToPath(new URL('../', import.meta.url)), server: { host: '127.0.0.1', port: 0 } })
  await server.listen()
  const baseUrl = `http://127.0.0.1:${server.httpServer.address().port}`
  const browser = await chromium.launch({ headless: true })
  try {
    for (const width of [320, 390, 768, 1440, 1680]) {
      const page = await browser.newPage({ viewport: { width, height: 900 } })
      // Sidebar styling now lives in the real React/Tailwind component.
      // Navigate to a local fixture instead of asserting obsolete handwritten CSS.
      await page.route('**/api/**', route => route.abort())
      await page.emulateMedia({ reducedMotion: 'reduce' })
      await page.goto(baseUrl + '/tests/fixtures/sidebar-qa.html')
      const rail = page.locator('aside.app-sidebar').first()
      await rail.waitFor({ state: 'attached' })
      if (width < 761) {
        assert.equal(await rail.isHidden(), true, 'desktop rail must be hidden on mobile')
      } else {
        const avatar = rail.locator('.app-sidebar-avatar')
        await avatar.waitFor({ state: 'visible' })
        const geometry = await avatar.evaluate(node => {
          const rect = el => {
            const r = el.getBoundingClientRect()
            return { width: r.width, height: r.height, x: r.x + r.width / 2, y: r.y + r.height / 2 }
          }
          return { avatar: rect(node), initials: rect(node.querySelector('.avatar-initials')), dot: rect(node.querySelector('.presence-dot')), display: getComputedStyle(node).display }
        })
        assert.equal(geometry.display, 'grid')
        assert.equal(geometry.avatar.width, 43)
        assert.equal(geometry.avatar.height, 43)
        assert.ok(Math.abs(geometry.avatar.x - geometry.initials.x) <= 1 && Math.abs(geometry.avatar.y - geometry.initials.y) <= 1, 'sidebar initials must be centered')
        assert.ok(geometry.dot.x > geometry.avatar.x && geometry.dot.y > geometry.avatar.y, 'sidebar presence indicator misplaced')
        await page.mouse.move(width - 30, 800)
        assert.equal(Math.round((await rail.boundingBox()).width), 76)
        await rail.hover({ position: { x: 36, y: 100 } })
        await page.waitForFunction(() => Math.round(document.querySelector('aside.app-sidebar').getBoundingClientRect().width) === 250)
        const first = rail.locator('nav button').first()
        const mainGap = await first.evaluate(button => button.querySelector('span').getBoundingClientRect().left - button.querySelector('svg').getBoundingClientRect().right)
        const travel = page.getByRole('complementary', { name: 'Hành trình', exact: true })
        const item = travel.getByRole('button', { name: 'Tổng quan', exact: true })
        await page.mouse.move(width - 30, 800)
        const measure = () => item.evaluate(button => ({ gap: button.querySelector('span').getBoundingClientRect().left - button.querySelector('svg').getBoundingClientRect().right, visibility: getComputedStyle(button.querySelector('span')).visibility }))
        const before = await measure()
        await item.hover()
        const after = await measure()
        assert.equal(before.visibility, 'visible')
        assert.ok(before.gap >= 12 && Math.abs(before.gap - after.gap) <= 1, 'always-expanded text must not jump on hover')
        assert.ok(Math.abs(before.gap - mainGap) <= 1, 'main and travel rail gaps must match')
        await travel.getByRole('button', { name: 'Địa điểm', exact: true }).click()
        const places = travel.getByRole('button', { name: 'Địa điểm', exact: true })
        assert.equal(await places.getAttribute('aria-current'), 'page')
        assert.equal(await places.locator('span').evaluate(node => getComputedStyle(node).fontWeight), '600')
        assert.equal(await item.locator('span').evaluate(node => getComputedStyle(node).fontWeight), '500')
        assert.equal(await item.locator('span').evaluate(node => getComputedStyle(node).fontSize), '14px')
        assert.equal(await places.locator('span').evaluate(node => getComputedStyle(node).fontSize), '14px')
        await rail.hover({ position: { x: 36, y: 100 } })
        await rail.getByRole('button', { name: 'Cài đặt', exact: true }).click()
        await page.mouse.move(width - 30, 800)
        assert.equal(Math.round((await rail.boundingBox()).width), 250)
        assert.equal(await first.locator('span').evaluate(node => getComputedStyle(node).visibility), 'visible')
        const secondary = rail.locator('.app-sidebar-secondary')
        assert.deepEqual(await secondary.evaluate(node => { const style = getComputedStyle(node); return [style.borderTopWidth, style.borderRightWidth, style.borderBottomWidth, style.borderLeftWidth] }), ['1px', '0px', '0px', '0px'])
        const utilities = await secondary.locator('button > span').evaluateAll(nodes => nodes.map(node => ({ size: getComputedStyle(node).fontSize, weight: getComputedStyle(node).fontWeight, gap: node.getBoundingClientRect().left - node.parentElement.querySelector('svg').getBoundingClientRect().right, active: node.parentElement.getAttribute('aria-current') === 'page' })))
        assert.ok(utilities.length >= 3)
        for (const utility of utilities) {
          assert.equal(utility.size, '14px')
          assert.equal(utility.weight, utility.active ? '600' : '500')
          assert.ok(Math.abs(utility.gap - mainGap) <= 1)
        }
      }
      await page.close()
      console.log(`PASS sidebar geometry and interaction at ${width}px`)
    }
  } finally {
    await browser.close()
    await server.close()
  }
}
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) await checkSidebarLayout()
