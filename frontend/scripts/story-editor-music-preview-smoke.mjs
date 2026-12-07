import assert from 'node:assert/strict'
import { chromium } from 'playwright'
const browser = await chromium.launch({ headless: true, args: ['--autoplay-policy=user-gesture-required'] })
try {
  const page = await browser.newPage()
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
  console.log(JSON.stringify({...result,elapsedMs:Date.now()-started}))
  assert.equal(result.audioPlaying,true)
  assert.equal(result.videoPlaying,true)
  assert.equal(result.audioMuted,false)
  await page.evaluate(() => window.__previewSmoke.root.unmount())
} finally { await browser.close() }
