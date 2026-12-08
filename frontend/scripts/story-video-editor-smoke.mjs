import assert from 'node:assert/strict'
import { chromium } from 'playwright'
const browser = await chromium.launch({ headless: true, args: ['--autoplay-policy=no-user-gesture-required'] })
try {
  const page = await browser.newPage()
  await page.goto(process.argv[2] || 'http://127.0.0.1:5191/', { waitUntil: 'domcontentloaded' })
  const result = await page.evaluate(async () => {
    const { renderEditedStoryVideo } = await import('/src/features/feed/utils/renderEditedStoryVideo.ts')
    const { emptyComposition } = await import('/src/features/feed/lib/storyEditorLayers.ts')
    const canvas = document.createElement('canvas')
    canvas.width = 160; canvas.height = 284
    const ctx = canvas.getContext('2d')
    ctx.fillStyle = '#123456'; ctx.fillRect(0, 0, canvas.width, canvas.height)
    const stream = canvas.captureStream(25)
    const context = new AudioContext()
    await context.resume()
    const tone = context.createOscillator()
    const destination = context.createMediaStreamDestination()
    tone.connect(destination)
    stream.addTrack(destination.stream.getAudioTracks()[0])
    const mime = ['video/mp4','video/webm;codecs=vp8,opus','video/webm'].find(type => MediaRecorder.isTypeSupported(type))
    const recorder = new MediaRecorder(stream, { mimeType: mime })
    const chunks = []
    recorder.ondataavailable = event => chunks.push(event.data)
    const stopped = new Promise(resolve => recorder.onstop = resolve)
    recorder.start()
    tone.start()
    const frames = setInterval(() => ctx.fillRect(0, 0, canvas.width, canvas.height), 40)
    await new Promise(resolve => setTimeout(resolve, 1500))
    recorder.stop(); await stopped
    clearInterval(frames)
    tone.stop(); stream.getTracks().forEach(track => track.stop()); await context.close()
    const type = recorder.mimeType.split(';')[0]
    const file = new File(chunks, type === 'video/mp4' ? 'fixture.mp4' : 'fixture.webm', {type})
    async function inspect(file, sample = false) {
      const video = document.createElement('video')
      video.muted = true; video.playsInline = true
      const url = URL.createObjectURL(file)
      try {
        video.src = url
        await new Promise((resolve, reject) => {
          video.onloadeddata = resolve
          video.onerror = reject
        })
        const stream = video.captureStream()
        await video.play()
        await new Promise(resolve => setTimeout(resolve, 200))
        const frame = document.createElement('canvas')
        frame.width = video.videoWidth; frame.height = video.videoHeight
        const ctx = frame.getContext('2d')
        ctx.drawImage(video, 0, 0)
        const pixel = Array.from(ctx.getImageData(Math.floor(frame.width / 2), Math.floor(frame.height / 2), 1, 1).data)
        return { audioTracks: stream.getAudioTracks().length, videoTracks: stream.getVideoTracks().length, duration: Number.isFinite(video.duration) ? video.duration : null, width:video.videoWidth, height:video.videoHeight, bytes:file.size, pixel: sample ? pixel : undefined }
      } finally { video.pause(); video.removeAttribute('src'); video.load(); URL.revokeObjectURL(url) }
    }
    const original = await inspect(file)
    const untouched = await renderEditedStoryVideo(file, {scene:emptyComposition, muted:false}, AbortSignal.timeout(25000))
    if (untouched !== file) throw new Error('Unedited video must skip re-encoding')
    const muted = await renderEditedStoryVideo(file, {scene:emptyComposition, muted:true}, AbortSignal.timeout(25000))
    const silent = await inspect(muted)
    const scene = {...emptyComposition, strokes:[{color:'#ff0000',points:[{x:300,y:640},{x:420,y:640}]}]}
    const edited = await renderEditedStoryVideo(file, {scene, muted:false}, AbortSignal.timeout(25000))
    const withLayer = await inspect(edited, true)
    const abort = new AbortController()
    const timer = setTimeout(() => abort.abort(), 250)
    let aborted = false
    try { await renderEditedStoryVideo(file, {scene, muted:true}, abort.signal) }
    catch (error) { if (!abort.signal.aborted) throw error; aborted = error?.name === 'AbortError' }
    finally { clearTimeout(timer) }
    return {original, silent, withLayer, aborted, passthrough:untouched === file}
  })
  console.log(JSON.stringify(result))
  assert.equal(result.passthrough, true)
  assert.equal(result.aborted, true)
  assert.equal(result.original.audioTracks, 1)
  assert.equal(result.silent.audioTracks, 0)
  assert.equal(result.silent.videoTracks, 1)
  assert.equal(result.withLayer.audioTracks, 1)
  assert.equal(result.withLayer.videoTracks, 1)
  assert.ok(result.withLayer.pixel[0] > 150 && result.withLayer.pixel[1] < 100, 'drawn layer is embedded')
} finally { await browser.close() }
