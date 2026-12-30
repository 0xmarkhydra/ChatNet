import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'
import { createServer } from 'vite'

const vite = await createServer({
  root: fileURLToPath(new URL('../', import.meta.url)),
  server: { host: '127.0.0.1', port: 0, strictPort: false },
})
let browser
try {
  await vite.listen()
  browser = await chromium.launch({ headless: true, channel: 'chrome' })
  const page = await browser.newPage({ serviceWorkers: 'block' })
  page.on('pageerror', error => console.error(error))
  const origin = new URL(vite.resolvedUrls.local[0]).origin
  // This projection test must not reach a live provider or any other network origin.
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    return url.origin === origin || url.protocol === 'data:' || url.protocol === 'blob:' ? route.continue() : route.abort()
  })
  // Keep real MapLibre projection and CSS, without requesting any tiles.
  await page.route('https://tiles.openfreemap.org/**', route =>
    route.fulfill({ json: { version: 8, sources: {}, layers: [] } }))
  const html = await vite.transformIndexHtml('/marker.html', `
    <!doctype html><html><head></head><body>
    <div id="root" style="width:960px;height:540px"></div>
    <script type="module">
      import React from 'react'
      import { createRoot } from 'react-dom/client'
      import { Marker } from 'maplibre-gl'
      import '/src/styles/sovo-tokens.css'
      import '/src/styles/tailwind.css'
      import '/src/styles/styles.css'
      import DiscoverMapCanvas from '/src/features/discover/components/DiscoverMapCanvas'
      const places = [
        { id: '1', name: 'Hà Nội', longitude: 105.85, latitude: 21.03 },
        { id: '2', name: 'Sa Pa', longitude: 103.84, latitude: 22.34 },
      ]
      const addTo = Marker.prototype.addTo
      Marker.prototype.addTo = function (map) {
        window.map = map
        return addTo.call(this, map)
      }
      const root = createRoot(document.getElementById('root'))
      function select(selected) {
        root.render(React.createElement(DiscoverMapCanvas, {
          places, selected, onSelect: select, onFailed: () => { throw Error('Map failed') },
        }))
      }
      select(null)
    </script></body></html>`)
  await page.route('**/marker.html', route => route.fulfill({ contentType: 'text/html', body: html }))
  await page.goto(vite.resolvedUrls.local[0] + 'marker.html')
  await page.waitForFunction(() => window.map?.loaded())
  const pin = page.getByRole('button', { name: 'Sa Pa' })
  const initial = await pin.boundingBox()
  await pin.click()
  await page.waitForFunction(() => !window.map.isMoving() && Math.abs(window.map.getCenter().lng - 103.84) < 1e-6)
  assert.ok((await pin.boundingBox()).width > initial.width, 'Selection should enlarge the pin')
  assert.equal(await pin.evaluate(button => getComputedStyle(button.closest('.maplibregl-marker')).zIndex), '10')
  const errors = await pin.evaluate(async button => {
    const map = window.map
    const canvas = map.getCanvas().getBoundingClientRect()
    const errors = []
    function measure() {
      const point = map.project([103.84, 22.34])
      const rect = button.getBoundingClientRect()
      errors.push(Math.hypot(
        rect.left + rect.width / 2 - canvas.left - point.x,
        rect.top + rect.height / 2 - canvas.top - point.y,
      ))
    }
    for (const zoom of [7.5, 6, 8]) {
      map.jumpTo({ center: [104.5, 22], zoom })
      await new Promise(requestAnimationFrame)
      measure()
    }
    for (const zoom of [6, 8]) {
      map.zoomTo(zoom, { duration: 300 })
      do {
        await new Promise(requestAnimationFrame)
        measure()
      } while (map.isMoving())
    }
    return errors
  })
  assert.equal(await pin.getAttribute('aria-pressed'), 'true')
  assert.ok(errors.every(error => error < 1), 'Marker drift in pixels: ' + errors.join(', '))
  console.log('PASS: Sa Pa stayed anchored across', errors.length, 'samples. Max drift (px):', Math.max(...errors))
} finally {
  await browser?.close()
  await vite.close()
}
