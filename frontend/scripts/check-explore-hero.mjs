import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { chromium, webkit, devices } from 'playwright'
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', 'src')
const css = readFileSync(resolve(root, 'features/discover/styles/explore-page.css'), 'utf8')
const engines = process.argv.includes('--webkit') ? [['WebKit', webkit]] : [['Chromium', chromium]]
for (const [name, engine] of engines) {
  const browser = await engine.launch({headless:true}).catch(error => {
    if (name !== 'Chromium' || !String(error).includes("Executable doesn't exist")) throw error
    return chromium.launch({headless:true,channel:'chrome'})
  })
  try {
    for (const width of [320, 375, 390, 414, 430, 1280]) {
      for (const zoom of [100, 150]) {
        const page = await browser.newPage({...devices['iPhone 13'], viewport:{width,height:width < 761 ? 844 : 800}})
        await page.setContent(`<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><style>
          html,body{margin:0;height:100%;font-family:Arial,sans-serif}
          .modern-shell{height:100dvh;display:flex;flex-direction:column;overflow:hidden;--soco-surface:#fff;--soco-text:#19233c;--soco-muted:#5b5b7b}
          .modern-frame{flex:1 1 auto;min-height:0}
          ${css}
          .explore-feature { -webkit-text-size-adjust:${zoom}%; text-size-adjust:${zoom}%; }
          </style><main class="modern-shell app-layout"><header style="height:88px">Sovo</header><div class="modern-frame" data-route-page="discover"><div class="explore-shell"><nav class="explore-tabs"><button>Tất cả</button></nav><main class="explore-page"><section class="explore-feature"><div class="explore-feature-content"><h2>Hôm nay bạn muốn khám phá gì?</h2><p>Tìm người mới, kết nối cộng đồng và khám phá các bài viết công khai trên ChatNet. Quét gần đây sẽ bật hiển thị vị trí gần nhất của bạn.</p><div class="explore-feature-actions"><button class="explore-feature-primary">Tìm người gần đây</button><button class="explore-feature-secondary">Tham gia cộng đồng</button><button class="explore-feature-secondary">Xem bài viết gần đây</button></div></div></section><section class="explore-shortcuts"><h2>Khám phá nhanh</h2><div style="height:800px"></div></section></main></div></div></main>`)
        const bounds = await page.evaluate(() => {
          const hero = document.querySelector('.explore-feature')
          const rect = hero.getBoundingClientRect()
          const content = document.querySelector('.explore-feature-content').getBoundingClientRect()
          const padding = getComputedStyle(hero)
          return {height:rect.height, content:content.height, top:content.top-rect.top, bottom:rect.bottom-content.bottom, left:content.left-rect.left, right:rect.right-content.right, padTop:parseFloat(padding.paddingTop), padBottom:parseFloat(padding.paddingBottom), padLeft:parseFloat(padding.paddingLeft), padRight:parseFloat(padding.paddingRight)}
        })
        assert.ok(bounds.top >= bounds.padTop - 1 && bounds.bottom >= bounds.padBottom - 1 && bounds.left >= bounds.padLeft - 1 && bounds.right >= bounds.padRight - 1, `${name} ${width}px text ${zoom}%: clipped hero ${JSON.stringify(bounds)}`)
        console.log(`PASS ${name} ${width}px text ${zoom}%: hero content fits (${Math.round(bounds.height)}px)`)
        await page.close()
      }
    }
  } finally { await browser.close() }
}
