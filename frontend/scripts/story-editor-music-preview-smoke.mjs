import assert from 'node:assert/strict'
import { chromium } from 'playwright'
const browser = await chromium.launch({ headless: true, args: ['--autoplay-policy=user-gesture-required'] })
try {
  const fixture = process.argv.includes('--fixture')
  const page = await browser.newPage(process.argv.includes('--mobile') ? { viewport:{width:390,height:844}, isMobile:true, hasTouch:true } : {})
  if (fixture) {
    // Deterministic synthetic audio; no production provider calls or test-account writes.
    const rate = 16000, samples = rate * 12
    const wav = Buffer.alloc(44 + samples * 2)
    wav.write('RIFF', 0); wav.writeUInt32LE(wav.length - 8, 4); wav.write('WAVEfmt ', 8)
    wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22)
    wav.writeUInt32LE(rate, 24); wav.writeUInt32LE(rate * 2, 28); wav.writeUInt16LE(2, 32)
    wav.writeUInt16LE(16, 34); wav.write('data', 36); wav.writeUInt32LE(samples * 2, 40)
    for (let i = 0; i < samples; i++) wav.writeInt16LE(Math.round(Math.sin(i * 2 * Math.PI * 440 / rate) * 1000), 44 + i * 2)
    const url = 'https://music-fixture.invalid/test.wav'
    await page.route('https://api.jamendo.com/**', route => route.fulfill({
      json:{headers:{status:'success'},results:[{id:'123456',name:'Fixture track',artist_name:'Fixture',audio:url,shareurl:'https://example.invalid/track',duration:12}]},
      headers:{'access-control-allow-origin':'*'}
    }))
    await page.route(url, async route => {
      await new Promise(resolve => setTimeout(resolve, 350))
      const match = /^bytes=(\d+)-(\d*)$/.exec(route.request().headers().range ?? '')
      if (match) {
        const start = Number(match[1]), end = Math.min(match[2] ? Number(match[2]) : wav.length - 1, wav.length - 1)
        if (start > end) return route.fulfill({status:416,headers:{'content-range':'bytes */'+wav.length}})
        return route.fulfill({status:206,body:wav.subarray(start,end+1),contentType:'audio/wav',headers:{'content-range':`bytes ${start}-${end}/${wav.length}`,'accept-ranges':'bytes','access-control-allow-origin':'*'}})
      }
      return route.fulfill({body:wav,contentType:'audio/wav',headers:{'accept-ranges':'bytes','access-control-allow-origin':'*'}})
    })
  }
  await page.goto(process.argv[2] || 'http://127.0.0.1:5191/', { waitUntil: 'domcontentloaded' })
  await page.evaluate(async () => {
    const path = '/src/features/feed/components/StoryComposer.tsx'
    const source = await fetch(path).then(r => r.text())
    const reactPath = source.match(/"(\/node_modules\/\.vite\/deps\/react\.js\?v=[^"]+)"/)?.[1]
    const React = (await import(reactPath)).default
    const entry = await fetch('/src/main.tsx').then(r => r.text())
    const domPath = entry.match(/"(\/node_modules\/\.vite\/deps\/react-dom_client\.js\?v=[^"]+)"/)?.[1]
    const { createRoot } = (await import(domPath)).default
    const { default: StoryComposer } = await import(path)
    const canvas = document.createElement('canvas')
    canvas.width = 160; canvas.height = 284
    const ctx = canvas.getContext('2d')
    ctx.fillStyle = '#345678'; ctx.fillRect(0,0,160,284)
    const stream = canvas.captureStream(25)
    const mime = ['video/mp4', 'video/webm;codecs=vp8', 'video/webm'].find(x => MediaRecorder.isTypeSupported(x))
    const recorder = new MediaRecorder(stream, {mimeType:mime})
    const chunks = []
    recorder.ondataavailable = event => chunks.push(event.data)
    const stopped = new Promise(resolve => recorder.onstop = resolve)
    recorder.start()
    const timer = setInterval(() => ctx.fillRect(0,0,160,284), 40)
    await new Promise(resolve => setTimeout(resolve, 10000))
    recorder.stop(); await stopped; clearInterval(timer); stream.getTracks().forEach(track => track.stop())
    const type = recorder.mimeType.split(';')[0]
    const file = new File(chunks, type === 'video/mp4' ? 'preview.mp4' : 'preview.webm', {type})
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    root.render(React.createElement(StoryComposer, {file,busy:false,onPublish:async()=>true,onBack(){},onClose(){},onChangeFile(){}}))
    window.__previewSmoke = {root,host}
  })
  const dialog = page.locator('dialog[open]').last()
  await dialog.locator('button[aria-label="Jamendo"]').click()
  await dialog.locator('button:has(.lucide-chevron-right)').nth(1).waitFor({timeout:15000})
  await dialog.locator('button:has(.lucide-chevron-right)').nth(1).click()
  await dialog.getByRole('button', {name:/Thêm vào Story|Add to Story/i}).click()
  const started = Date.now()
  await page.waitForFunction(() => {
    const host = window.__previewSmoke.host
    const audio = host.querySelector('audio')
    const video = host.querySelector('video')
    return audio && video && !audio.paused && !video.paused && audio.currentTime > .2
  }, null, {timeout:14000})
  const result = await page.evaluate(() => {
    const host = window.__previewSmoke.host
    const audio = host.querySelector('audio'), video = host.querySelector('video')
    return {audioPlaying:!audio.paused, videoPlaying:!video.paused, audioTime:audio.currentTime, videoTime:video.currentTime, audioMuted:audio.muted}
  })
  console.log(JSON.stringify({...result,fixture,elapsedMs:Date.now()-started}))
  if (fixture) assert.ok(Math.abs(result.audioTime - result.videoTime) < .5, 'preview tracks the visual clock')
  assert.equal(result.audioPlaying,true)
  assert.equal(result.videoPlaying,true)
  assert.equal(result.audioMuted,false)
  await page.evaluate(() => window.__previewSmoke.root.unmount())
} finally { await browser.close() }
