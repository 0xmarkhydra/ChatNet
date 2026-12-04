import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'

// Isolated layout test of the *real* mobile CSS rules. No account or backend
// is required; browser geometry verifies inner scroll instead of page scroll.
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'src')
const readCss = path => readFileSync(resolve(root, path), 'utf8')
const css = [
  readCss('styles/bottom-nav-glass.css'),
  readCss('styles/adaptive-pwa.css'),
  readCss('features/discover/styles/explore-page.css'),
].join('\n')
// Use the actual control element from the React component, not an invented footer.
const component = readCss('features/calls/components/AmbientInterpretation.tsx')
const controlTag = component.match(/<(\w+)[^>]*data-testid="interpretation-controls"/)?.[1]
assert.ok(controlTag, 'Interpreter control element exists')
const legacyCss = readCss('styles/styles.css')
const browser = await chromium.launch({ headless: true }).catch(error => {
  if (!String(error).includes("Executable doesn't exist")) throw error
  return chromium.launch({ headless: true, channel: 'chrome' })
})
try {
  for (const width of [320, 375, 430]) {
    const page = await browser.newPage({ viewport: { width, height: 760 }, isMobile: true, hasTouch: true })
    const cards = Array.from({ length: 9 }, (_, i) =>
      '<article class="explore-step">Mục khám phá ' + i + '</article>').join('')
    const tabs = Array.from({ length: 8 }, (_, i) =>
      '<button type="button">Danh mục ' + i + '</button>').join('')
    await page.setContent(`<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><style>
      *, *::before, *::after { box-sizing:border-box }
      html, body { margin:0; height:100%; overflow:hidden }
      .modern-shell.app-layout { display:flex; flex-direction:column; height:100dvh; overflow:hidden }
      .modern-shell.app-layout > .chatnet-appbar { height:52px; flex:0 0 auto; background:white }
      .modern-shell.app-layout > .mobile-search-dock { height:60px; flex:0 0 auto; background:white }
      .modern-shell.app-layout > .modern-frame { flex:1 1 auto; min-height:0; width:100%; }
      ${css}
      </style></head><body>
      <main class="modern-shell app-layout">
        <header class="chatnet-appbar app-unified-header"><span class="appbar-brand">Sovo</span></header>
        <div class="mobile-search-dock"><input aria-label="Tìm kiếm" /></div>
        <section class="modern-frame" data-route-page="discover">
          <div class="explore-shell">
            <nav class="explore-tabs" aria-label="Danh mục khám phá">${tabs}</nav>
            <main class="explore-page">
              <div class="explore-content-layout explore-content-layout-single">
                <div class="explore-main-column">${cards}</div>
              </div>
            </main>
          </div>
        </section>
        <nav class="bottom-navigation"><button>Chat</button></nav>
      </main>
      </body></html>`)
    const start = await page.evaluate(() => {
      const content = document.querySelector('.explore-page')
      const frame = document.querySelector('.modern-frame')
      return {
        overflow: getComputedStyle(content).overflowY,
        client: content.clientHeight,
        scroll: content.scrollHeight,
        padding: getComputedStyle(frame).paddingBottom,
        headerY: document.querySelector('.chatnet-appbar').getBoundingClientRect().top,
        dockY: document.querySelector('.mobile-search-dock').getBoundingClientRect().top,
        navY: document.querySelector('.bottom-navigation').getBoundingClientRect().top,
      }
    })
    assert.equal(start.overflow, 'auto', width + ': Explore content must scroll vertically')
    assert.ok(start.scroll > start.client, width + ': content should exceed its viewport')
    assert.equal(start.padding, '0px', width + ': no blank frame gap behind footer')
    const after = await page.evaluate(() => {
      const content = document.querySelector('.explore-page')
      content.scrollTop = 180
      const tabs = document.querySelector('.explore-tabs')
      tabs.scrollLeft = 120
      return {
        top: content.scrollTop,
        documentTop: document.documentElement.scrollTop,
        headerY: document.querySelector('.chatnet-appbar').getBoundingClientRect().top,
        dockY: document.querySelector('.mobile-search-dock').getBoundingClientRect().top,
        navY: document.querySelector('.bottom-navigation').getBoundingClientRect().top,
        tabsScrollLeft: tabs.scrollLeft,
        tabsPosition: getComputedStyle(tabs).position,
        tabsTop: tabs.getBoundingClientRect().top,
        tabsBottom: tabs.getBoundingClientRect().bottom,
        frameTop: document.querySelector('.modern-frame').getBoundingClientRect().top,
        dockBottom: document.querySelector('.mobile-search-dock').getBoundingClientRect().bottom,
        tabsClickable: (() => {
          const rect = tabs.getBoundingClientRect()
          const hit = document.elementFromPoint(rect.left + 20, rect.top + 20)
          return hit === tabs || tabs.contains(hit)
        })(),
      }
    })
    assert.equal(after.tabsPosition, 'relative', width + ': category navigation must be in its own fixed flex row')
    assert.ok(after.tabsTop >= after.frameTop - 1 && after.tabsTop >= after.dockBottom - 1, width + ': tabs cannot be covered by the header/search dock')
    assert.ok(after.tabsClickable, width + ': tabs should be visible and clickable after scrolling')
    assert.ok(after.top > 60, width + ': touch viewport can scroll')
    assert.equal(after.documentTop, 0, width + ': document remains stationary')
    assert.equal(after.headerY, start.headerY, width + ': header not pulled with content')
    assert.equal(after.dockY, start.dockY, width + ': search not pulled with content')
    assert.equal(after.navY, start.navY, width + ': footer not pulled with content')
    assert.ok(after.tabsScrollLeft > 0, width + ': horizontal tabs remain independently scrollable')
    const atEnd = await page.evaluate(() => {
      const shell = document.querySelector('.modern-shell')
      const content = document.querySelector('.explore-page')
      const tabs = document.querySelector('.explore-tabs')
      content.scrollTop = content.scrollHeight
      const bounds = tabs.getBoundingClientRect()
      const hit = document.elementFromPoint(bounds.left + 22, bounds.top + 22)
      return {
        hidden: shell.classList.contains('mobile-chrome-hidden'),
        scrollTop: content.scrollTop,
        tabsTop: bounds.top,
        frameTop: document.querySelector('.modern-frame').getBoundingClientRect().top,
        clickable: hit === tabs || tabs.contains(hit),
      }
    })
    assert.equal(atEnd.hidden, false, width + ': chrome stays visible at the end')
    assert.ok(atEnd.scrollTop > 100, width + ': content scrolls to its end')
    assert.ok(atEnd.tabsTop >= atEnd.frameTop - 1, width + ': tabs remain above scrolling content at the end')
    assert.ok(atEnd.clickable, width + ': tabs remain clickable with header/footer visible')
    console.log('PASS ' + width + 'px Explore: vertical scroll, horizontal tabs, stable chrome, no footer gap')
    await page.addStyleTag({ content: legacyCss })
    for (const height of [490, 640, 760]) {
      await page.setViewportSize({ width, height })
      await page.evaluate(controlTag => {
        const current = document.querySelector('.explore-shell > main')
        const pane = document.createElement('main')
        pane.className = 'explore-interpretation-pane'
        pane.style.cssText = 'display:flex;flex-direction:column;min-width:0'
        pane.innerHTML = '<section style="display:flex;flex-direction:column;gap:8px;padding:8px"><header style="flex:none;height:60px">Phiên dịch</header><div style="display:flex;flex:1;min-height:0;flex-direction:column;gap:8px"><div data-testid="interpretation-scroll" style="flex:1;min-height:0;overflow-y:auto"><div style="height:500px">Nội dung phiên dịch</div></div><\x27 + controlTag + \x27 data-testid="interpretation-controls" style="flex:none;padding:8px"><button style="display:block;width:100%;height:48px">Bắt đầu phiên dịch</button><div style="height:48px">Công cụ</div></\x27 + controlTag + \x27></div></section>'
        current.replaceWith(pane)
      }, controlTag)
      const button = page.getByRole('button', { name: 'Bắt đầu phiên dịch' })
      assert.ok(await button.isVisible(), width + ': actual control tag must survive legacy mobile CSS')
      const geometry = await button.evaluate(el => {
        const rect = el.getBoundingClientRect()
        const dock = document.querySelector('.bottom-navigation').getBoundingClientRect()
        const hit = document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2)
        return { top: rect.top, bottom: rect.bottom, dockTop: dock.top, hit: hit === el || el.contains(hit) }
      })
      assert.ok(geometry.top >= 0 && geometry.bottom <= geometry.dockTop, width + 'x' + height + ': microphone must not be covered by the navigation dock')
      assert.ok(geometry.hit, width + 'x' + height + ': microphone must be clickable')
      console.log('PASS ' + width + 'x' + height + ' Explore interpretation pane: microphone accessible')
    }
    await page.close()
  }
  const desktop = await browser.newPage({ viewport: { width: 1280, height: 800 } })
  await desktop.setContent(`<style>${css}
    .interpretation-shortcut { position: fixed; bottom: 24px; right: 16px; width: 44px; height: 44px; border-radius: 50%; }
    .bottom-navigation { display: flex; }
    </style><main class="modern-shell app-layout"><nav class="bottom-navigation">Navigation</nav>
    <a href="#translation" class="interpretation-shortcut" data-testid="global-interpretation-shortcut" aria-label="Phiên dịch">A<span class="interpretation-shortcut-label">Phiên dịch</span></a></main>`)
  const shortcut = desktop.getByRole('link', { name: 'Phiên dịch' })
  const label = shortcut.locator('.interpretation-shortcut-label')
  assert.equal(await label.isVisible(), false)
  await shortcut.hover()
  await label.waitFor({ state: 'visible' })
  assert.equal(await label.textContent(), 'Phiên dịch')
  await desktop.mouse.move(10, 10)
  await label.waitFor({ state: 'hidden' })
  await shortcut.focus()
  await label.waitFor({ state: 'visible' })
  console.log('PASS desktop: tooltip hover, mouse leave, keyboard focus')
  await desktop.close()

  const mobile = await browser.newPage({ viewport: { width: 375, height: 667 }, isMobile: true, hasTouch: true })
  await mobile.setContent(`<meta name="viewport" content="width=device-width,initial-scale=1"><style>${css}</style>
    <main class="modern-shell app-layout"><nav class="bottom-navigation"><button>Chat</button></nav></main>`)
  const dock = mobile.locator('.bottom-navigation')
  assert.equal(await dock.isVisible(), true)
  await mobile.evaluate(() => document.body.classList.add('interpretation-fullscreen-active'))
  assert.equal(await dock.isVisible(), false)
  await mobile.evaluate(() => document.body.classList.remove('interpretation-fullscreen-active'))
  assert.equal(await dock.isVisible(), true)
  console.log('PASS PWA: navigation hidden in fullscreen and restored on exit')
  await mobile.close()
} finally {
  await browser.close()
}
