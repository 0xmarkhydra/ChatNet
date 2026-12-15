import assert from 'node:assert/strict'
import { chromium } from 'playwright'

const browser = await chromium.launch({ headless: true, args: ['--autoplay-policy=user-gesture-required'] })
try {
  const page = await browser.newPage()
  const slow = process.argv.includes('--slow')

  const requests = []
  page.on('request', request => {
    if (request.url().startsWith('https://api.jamendo.com/v3.0/tracks/?')) requests.push(request.url())
  })
  await page.goto(process.argv[2] || 'http://127.0.0.1:5191/', { waitUntil: 'domcontentloaded' })
  await page.evaluate(async () => { await import('/src/features/feed/lib/storyAudioCache.ts') })
  if (slow) {
    const cdp = await page.context().newCDPSession(page)
    await cdp.send('Network.enable')
    await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 400, downloadThroughput: 750 * 1024 / 8, uploadThroughput: 250 * 1024 / 8, connectionType: 'cellular3g' })
  }
  await page.evaluate(async () => {
    const manager = await import('/src/features/feed/lib/storyAudioCache.ts')
    const tracks = ['2069449', '1538710'].map(trackId => ({ provider: 'jamendo', trackId, title: '', artist: '', start: 0, duration: 10 }))
    const test = { manager, tracks, player: null, lease: null, started: null }
    window.__storyAudioSmoke = test
    tracks.forEach(track => manager.preloadStoryAudio(track, 'intent'))
    // Model a user spending seven seconds in the Feed before opening a Story.
    await new Promise(resolve => setTimeout(resolve, 7000))
    const button = document.createElement('button')
    button.id = 'story-audio-smoke-open'
    button.textContent = 'Open audio smoke'
    button.onclick = () => {
      test.started = performance.now()
      manager.startPreparedStoryAudio(tracks[0])
      test.lease = manager.takeStoryAudio(tracks[0])
      test.player = test.lease.audio
      void test.lease.ready.then(() => test.player.play()).catch(() => {})
    }
    document.body.prepend(button)
  })
  await page.locator('#story-audio-smoke-open').click()
  await page.waitForFunction(() => window.__storyAudioSmoke.player?.currentTime > .1, null, { timeout: 20000 })
  const initial = await page.evaluate(() => {
    const test = window.__storyAudioSmoke
    return { ms: Math.round(performance.now() - test.started), paused: test.player.paused }
  })
  const switched = await page.evaluate(async () => {
    const test = window.__storyAudioSmoke
    test.lease.dispose()
    test.lease = test.manager.takeStoryAudio(test.tracks[1])
    await test.lease.ready
    await test.lease.audio.play()
    return { samePlayer: test.lease.audio === test.player, paused: test.player.paused }
  })
  assert.equal(initial.paused, false)
  assert.equal(switched.samePlayer, true)
  assert.equal(switched.paused, false)
  const stopped = await page.evaluate(() => {
    const test = window.__storyAudioSmoke
    test.lease.dispose()
    const stopped = test.player.paused && !test.player.getAttribute('src')
    test.manager.clearStoryAudioRuntime()
    return stopped
  })
  assert.equal(stopped, true)
  if (!slow) assert.equal(requests.length, 1, 'two warmed tracks must share one URL batch')
  console.log(JSON.stringify({ slow, initial, switched, stopped, batchRequests: requests.length }))
} finally { await browser.close() }
