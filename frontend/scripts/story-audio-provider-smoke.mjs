import { chromium } from 'playwright'
const browser = await chromium.launch({ headless: true })
try {
  const page = await browser.newPage()
  await page.goto(process.argv[2] || 'http://127.0.0.1:5191/', { waitUntil: 'domcontentloaded' })
  const result = await page.evaluate(async () => {
    // Vite transforms this module's import.meta.env. The public Jamendo client ID is not logged.
    const { jamendoMusicProvider, resolveStoryMusicBatch } = await import('/src/features/feed/api/musicProvider.ts')
    const [first, second] = await Promise.all([
      jamendoMusicProvider.search('', AbortSignal.timeout(12000)),
      jamendoMusicProvider.search('rock', AbortSignal.timeout(12000)),
    ])
    const tracks = [...new Map([...first, ...second].map(track => [track.id, track])).values()].slice(0, 30)
    const ids = tracks.map(track => track.id)
    const results = []
    for (const format of ['mp31', 'mp32']) {
      const before = performance.now()
      const urls = await resolveStoryMusicBatch(ids, AbortSignal.timeout(20000), format)
      const resolveMs = Math.round(performance.now() - before)
      const entries = []
      for (let i = 0; i < tracks.length; i += 3) {
        entries.push(...await Promise.all(tracks.slice(i, i + 3).map(async track => {
          const started = performance.now()
          const audio = new Audio()
          audio.muted = true
          audio.preload = 'auto'
          try {
            const url = urls.get(track.id)
            if (!url) throw new Error('missing URL')
            const offset = Math.max(0, Math.min(20, (track.duration ?? 25) - 5))
            await new Promise((resolve, reject) => {
              const timer = setTimeout(() => reject(new Error('media timeout')), 10000)
              audio.addEventListener('canplay', () => { clearTimeout(timer); resolve() }, { once: true })
              audio.addEventListener('error', () => { clearTimeout(timer); reject(new Error('media error ' + audio.error?.code)) }, { once: true })
              audio.src = url
              audio.currentTime = offset
            })
            return { id: track.id, ok: true, ms: Math.round(performance.now() - started) }
          } catch (error) {
            return { id: track.id, ok: false, error: error.message, ms: Math.round(performance.now() - started) }
          } finally {
            audio.pause(); audio.removeAttribute('src'); audio.load()
          }
        })))
      }
      results.push({ format, resolveMs, entries })
    }
    return { count: ids.length, results }
  })
  console.log(JSON.stringify(result))
  for (const {format, resolveMs, entries} of result.results) {
    const ok = entries.filter(item => item.ok).map(item => item.ms).sort((a,b)=>a-b)
    console.log(format, 'batch', resolveMs, 'ms; playable', ok.length + '/' + entries.length, 'median', ok[Math.floor(ok.length/2)], 'ms; p90', ok[Math.floor(ok.length*.9)], 'ms')
  }
  if (result.count < 30 || result.results.some(({entries}) => entries.some(item => !item.ok))) process.exitCode = 1
} finally { await browser.close() }
