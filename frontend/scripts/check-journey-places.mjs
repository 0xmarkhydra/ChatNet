// Run from frontend with Playwright installed. No account or live API is used.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const catalog = readFileSync(new URL('../../backend/cmd/feed/travel_catalog.go', import.meta.url), 'utf8')
const provinces = Array.from(catalog.matchAll(/\{"(\d{2})", "([^"]+)"\}/g), ([,code,name]) => ({code,name}))
assert.equal(provinces.length, 34)

const fixture = `
import React from 'react'
import { createRoot } from 'react-dom/client'
import boundaries from '/src/features/profile/assets/travel-boundaries.json'
import JourneyPlaces from '/src/features/profile/components/JourneyPlaces'
import { UiLocaleContext } from '/src/shared/i18n/locale'
import '/src/styles/sovo-tokens.css'
import '/src/styles/tailwind.css'
import '/src/styles/styles.css'
import '/src/styles/mobile.css'
import '/src/styles/soco-theme.css'
import '/src/styles/soco-screens.css'
const spot = {
  postId:71,label:'Cafe Mây',province:'01',country:'VN',createdAt:'2026-11-25T14:00:00Z',
  visits:2,media:[{kind:'image',url:location.origin + '/src/features/profile/components/travel-art-bay.webp'}],
}
const places = [
  spot,
  {...spot, postId:64, label:'Điểm ngắm hoàng hôn bên suối',province:'',country:'',visits:1,media:[]},
  {...spot, postId:12, label:'Tokyo',province:'',country:'JP',visits:1,media:[]},
]
const props = {
  passport:{data:{geographyVersion:boundaries.version,catalogVersion:boundaries.catalogVersion,countries:[],provinces:[{code:'01',firstVisitedAt:spot.createdAt}]},catalog:{provinces:${JSON.stringify(provinces)}}},
  privateData:{wishes:['40'],writable:false},search:'', onOpenId:id=>document.body.dataset.opened=id,
  request:async path => {
    if(!path.startsWith('/api/feed/travel/me/visited')) throw Error(path)
    return Response.json({items:path.endsWith('?at=71') ? [
      {...spot,content:'📍 Cafe Mây\\nCoffee and friends'},
      {...spot,postId:33,content:'📍 Cafe Mây\\nFirst visit',media:[{kind:'video',url:location.origin+'/fixture.mp4'}]},
    ] : places,nextCursor:null})
  }
}
const root = createRoot(document.getElementById('root'))
window.setLocale = locale => root.render(React.createElement(UiLocaleContext.Provider,{value:{locale}},React.createElement(JourneyPlaces,props)))
window.setLocale('en')
`
const server = await createServer({
  root:fileURLToPath(new URL('../',import.meta.url)),
  server:{host:'127.0.0.1',port:0,strictPort:false,open:false},
  plugins:[{name:'journey-fixture',transformIndexHtml:{order:'pre',handler:()=>
    '<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><main id="root" class="@container min-w-0"></main><script type="module">'+fixture+'</script>'}}],
})
let browser
try {
  await server.listen()
  browser=await chromium.launch({headless:true})
  for(const width of [360,1280]){
    const page=await browser.newPage({viewport:{width,height:800}})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.setDefaultTimeout(20000)
    // Verify the external navigation without sending test queries to Google.
    await page.context().route('https://www.google.com/maps/**', route => route.fulfill({body:'',contentType:'text/html'}))
    await page.goto(server.resolvedUrls.local[0])
    await page.getByText('Cafe Mây',{exact:true}).first().waitFor()
    assert.deepEqual(errors,[])
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true)
    const map = page.locator('svg:has(path[data-code])').first()
    const picker = page.getByRole('combobox', {name:'Provinces in Vietnam'})
    await picker.waitFor()
    const provinceSelect = await picker.elementHandle()
    assert.equal(await map.locator('path[data-code]').count(), 34)
    // Each callout should lead to a real point within the corresponding polygon.
    const misses = await map.evaluate(svg => {
      const pins = svg.querySelectorAll('circle')
      return [...svg.querySelectorAll('path[data-code]')].flatMap((path, i) => {
        const pin = pins[i]
        const point = new DOMPoint(pin.cx.baseVal.value, pin.cy.baseVal.value)
          .matrixTransform(svg.getScreenCTM()).matrixTransform(path.getScreenCTM().inverse())
        return path.isPointInFill(point) ? [] : [path.dataset.code]
      })
    })
    assert.deepEqual(misses, [])
    await picker.selectOption('40')
    await page.getByRole('heading',{name:'Nghệ An',exact:true}).first().waitFor()
    for (const locale of ['vi','zh','ja','ko','en']) {
      const previous = await provinceSelect.getAttribute('aria-label')
      await page.evaluate(lang => window.setLocale(lang),locale)
      await page.waitForFunction(([el,old]) => el.getAttribute('aria-label') !== old, [provinceSelect,previous])
      assert.equal(await provinceSelect.inputValue(),'40')
      assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true)
    }
    // Only Hà Nội is recorded. Opening another province must not default to that visit.
    for (const [code, name, state] of [['42','Hà Tĩnh','Not recorded'], ['40','Nghệ An','Saved'], ['01','Hà Nội','First recorded']]) {
      await picker.selectOption(code)
      await page.getByRole('article').getByRole('button',{name:'Map',exact:true}).click()
      const atlas = page.getByRole('dialog')
      await atlas.locator('[data-place]').first().waitFor()
      const row = atlas.locator('[data-place][aria-pressed="true"]')
      assert.equal(await row.getAttribute('data-place'),code)
      assert.ok((await row.innerText()).includes(state))
      assert.equal(await atlas.locator('[data-place="01"]').count(),1)
      const marker = atlas.getByRole('button',{name,exact:true,pressed:true})
      await marker.waitFor()
      await page.waitForFunction(() => {
        const stage = document.querySelector('[role="dialog"] canvas')?.parentElement
        const pin = stage?.querySelector('button[aria-pressed="true"]')
        return pin && Math.abs(pin.offsetLeft-stage.clientWidth/2)<2 && Math.abs(pin.offsetTop-stage.clientHeight/2)<2
      })
      const link = atlas.getByRole('link',{name:'View '+name,exact:true})
      const [maps] = await Promise.all([page.waitForEvent('popup'), link.click()])
      await maps.waitForLoadState()
      const url = new URL(maps.url())
      assert.equal(url.origin + url.pathname,'https://www.google.com/maps/search/')
      assert.equal(url.searchParams.get('api'),'1')
      assert.equal(url.searchParams.get('query'),name + ', Vietnam')
      await maps.close()
      if (code === '42') {
        await atlas.locator('[data-place="01"]').click()
        const href = await atlas.getByRole('link',{name:'View Hà Nội',exact:true}).getAttribute('href')
        assert.equal(new URL(href).searchParams.get('query'),'Hà Nội, Vietnam')
      }
      await page.keyboard.press('Escape')
      await atlas.waitFor({state:'hidden'})
    }
    await picker.selectOption('40')
    await map.scrollIntoViewIfNeeded()
    const point = await map.locator('circle').nth(provinces.findIndex(p => p.code === '01')).evaluate(pin => {
      const screen = new DOMPoint(pin.cx.baseVal.value, pin.cy.baseVal.value)
        .matrixTransform(pin.ownerSVGElement.getScreenCTM())
      return [screen.x, screen.y]
    })
    await page.mouse.click(...point)
    await page.getByRole('heading',{name:'Hà Nội',exact:true}).first().waitFor()
    assert.equal(await picker.inputValue(),'01')
    const search=page.getByRole('searchbox',{name:'Search visited places'})
    await search.fill('ngam hoang')
    await page.getByText('Điểm ngắm hoàng hôn bên suối').waitFor()
    assert.equal(await page.getByText('Tokyo',{exact:true}).count(),0)
    await search.clear()
    await page.getByRole('button',{name:'Abroad',exact:true}).click()
    await page.getByText('Tokyo',{exact:true}).waitFor()
    assert.equal(await page.getByText('Cafe Mây',{exact:true}).count(),0)
    await page.getByRole('button',{name:'All',exact:true}).first().click()
    const card=page.getByRole('button',{name:/Cafe Mây/})
    await card.locator('img').evaluate(img=>img.decode())
    await card.click()
    const dialog=page.getByRole('dialog')
    await dialog.getByText('Coffee and friends').waitFor()
    assert.equal(await dialog.locator('video').count(),1)
    assert.equal(await dialog.evaluate(el=>el.scrollWidth<=el.clientWidth+1),true)
    await dialog.getByRole('button',{name:'Open post'}).last().click()
    await dialog.waitFor({state:'hidden'})
    assert.equal(await page.getAttribute('body','data-opened'),'33')
    assert.deepEqual(errors,[])
    console.log('PASS',width,'px — province shapes, selection, locales, cards, region, search, cover, history, media and opening original post')
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}
