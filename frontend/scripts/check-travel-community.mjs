// Run from frontend with node scripts/check-travel-community.mjs.
// No credentials, remote requests or changes to user data.
import assert from 'node:assert/strict'
import { existsSync } from 'node:fs'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const server = await createServer({ server: { host: '127.0.0.1', port: 0, open: false, hmr: false } })
let browser
try {
  await server.listen()
  const origin = server.resolvedUrls.local[0]
  const html = await server.transformIndexHtml('/travel-fixture.html', `
    <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
    <body><main id="root"></main><script type="module">
    import {createElement as h} from 'react'
    import {createRoot} from 'react-dom/client'
    import {MemoryRouter} from 'react-router-dom'
    import {UiLocaleContext} from '/src/shared/i18n/locale'
    import TravelCommunity from '/src/features/discover/components/TravelCommunity'
    import '/src/styles/tailwind.css'
    import '/src/styles/styles.css'
    import '/src/styles/soco-theme.css'
    const request = async path => {
      if (path.startsWith('/api/feed/places?')) return Response.json([{id:'vn-01',name:'Hà Nội',kind:'province',latitude:21,longitude:105}])
      if (path.startsWith('/api/feed/topics?')) return Response.json([{key:'trekking',name:'Trekking'}])
      if (path.endsWith('/trips')) return Response.json([])
      if (path.includes('/entries?')) return Response.json({items:[],hasMore:false})
      throw Error(path)
    }
    createRoot(document.getElementById('root')).render(h(UiLocaleContext.Provider,
      {value:{locale:'en'}}, h(MemoryRouter,{}, h(TravelCommunity,{request,initialPlace:'vn-01',initialTopic:'trekking'}))))
    </script></body></html>`)
  browser = await chromium.launch(existsSync(chromium.executablePath()) ? {} : { channel: 'chrome' })
  for (const width of [360, 1280]) {
    const page = await browser.newPage({viewport:{width,height:800}})
    const errors = []
    page.on('pageerror', err => errors.push(err.message))
    await page.route('**/*', route => {
      const url = route.request().url()
      if (url === origin+'travel-fixture.html') return route.fulfill({contentType:'text/html',body:html})
      return url.startsWith(origin) ? route.continue() : route.abort()
    })
    await page.goto(origin+'travel-fixture.html')
    await page.getByRole('button',{name:'Events',exact:true}).click({timeout:15000})
    await page.getByRole('button',{name:'Create',exact:true}).click({timeout:10000})
    const form = page.locator('form').last()
    await form.locator('textarea').fill('Test event',{timeout:5000})
    assert.equal(await form.locator('input[type=checkbox]').isChecked(),false)
    assert.equal(await form.locator('select').first().inputValue(),'vn-01')
    assert.equal(await form.locator('select').nth(1).inputValue(),'trekking')
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),true)
    assert.deepEqual(errors, [])
    console.log('Travel community event form passed at',width)
    await page.close()
  }
} finally {
  await browser?.close()
  await server.close()
}
