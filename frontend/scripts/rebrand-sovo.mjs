import assert from 'node:assert/strict'
import { readFile, writeFile } from 'node:fs/promises'
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { chromium } from 'playwright'

const root = fileURLToPath(new URL('../../', import.meta.url))
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const mark = await readFile(resolve(root,'frontend/public/soco-mark.svg'),'utf8')
const mask = await readFile(resolve(root,'frontend/public/soco-maskable.svg'),'utf8')
for (const svg of [mark,mask]) assert.ok(!/<script|<foreignObject|(?:href|src)\s*=|url\(https?:/i.test(svg))
const files = execFileSync('git',['ls-files'],{cwd:root,encoding:'utf8'}).trim().split(/\r?\n/)
const targets = files.filter(p => /^mobile\/(android\/app\/src\/main\/res\/mipmap-[^/]+\/ic_launcher\.png|(?:ios|macos)\/Runner\/Assets\.xcassets\/AppIcon\.appiconset\/[^/]+\.png|web\/(?:favicon\.png|icons\/Icon-[^/]+\.png))$/.test(p))
const browser = await chromium.launch()
try {
  const page = await browser.newPage({deviceScaleFactor:1})
  await page.route('**/*', route => route.abort())
  const cache = new Map()
  async function raster(size,opaque=false) {
    const key = size+':'+opaque
    if (!cache.has(key)) {
      await page.setViewportSize({width:size,height:size})
      await page.setContent('<style>html,body{margin:0}svg{display:block;width:100vw;height:100vh}</style>'+(opaque?mask:mark))
      cache.set(key,await page.screenshot({omitBackground:!opaque}))
    }
    return cache.get(key)
  }
  for (const p of targets) {
    const old=await readFile(resolve(root,p))
    const size=old.readUInt32BE(16)
    assert.equal(size,old.readUInt32BE(20),p)
    await writeFile(resolve(root,p),await raster(size,/ios\/|maskable|android\//.test(p)))
  }
  const sizes=[16,32,48,64,128,256]
  const pngs=[] // Rasterize serially using one page.
  for(const n of sizes) pngs.push(await raster(n))
  const header=Buffer.alloc(6+16*sizes.length)
  header.writeUInt16LE(1,2); header.writeUInt16LE(sizes.length,4)
  let offset=header.length
  for(let i=0;i<sizes.length;i++){
    const n=sizes[i], pos=6+16*i
    header[pos]=header[pos+1]=n===256?0:n
    header.writeUInt16LE(1,pos+4); header.writeUInt16LE(32,pos+6)
    header.writeUInt32LE(pngs[i].length,pos+8); header.writeUInt32LE(offset,pos+12)
    offset+=pngs[i].length
  }
  await writeFile(resolve(root,'mobile/windows/runner/resources/app_icon.ico'),Buffer.concat([header,...pngs]))
  const tray=await raster(32)
  const trayFile=resolve(root,'desktop/src/tray-icon.cjs')
  const previous=await readFile(trayFile,'utf8')
  const previousHash=previous.match(/PNG SHA-256: ([a-f0-9]{64})/)[1]
  const hash=sha(tray)
  await writeFile(trayFile,"'use strict'\n\n// 32px raster of frontend/public/soco-mark.svg.\n// PNG SHA-256: "+hash+".\nmodule.exports = 'data:image/png;base64,"+tray.toString('base64')+"'\n")
  const test=resolve(root,'desktop/test/window.test.cjs')
  await writeFile(test,(await readFile(test,'utf8')).replace(previousHash,hash))
  await writeFile(resolve(root,'frontend/public/icon.svg'),mark)
  await writeFile(resolve(root,'frontend/public/icon-maskable.svg'),mask)
  console.log('PASS: generated '+targets.length+' mobile PNGs, Windows ICO, tray and PWA fallback SVGs')
} finally { await browser.close() }
