import { resolveStoryMusicBatch, type StoryAudioFormat } from '../api/musicProvider'
import type { StoryMusic } from '../types'

const TTL = 120_000
const MAX_URLS = 64
const MAX_BATCH = 12
const MAX_QUEUED = 16
const MAX_PRELOADS = 3
export const STORY_SOUND_KEY = 'chatnet.story.muted'
type Priority = 'visible' | 'nearby' | 'intent'
const rank: Record<Priority, number> = { visible: 0, nearby: 1, intent: 2 }

export function readStoryMuted() {
  try { return window.localStorage.getItem(STORY_SOUND_KEY) === 'true' } catch { return false }
}
export function writeStoryMuted(muted: boolean) {
  try { window.localStorage.setItem(STORY_SOUND_KEY, String(muted)) } catch { /* storage unavailable */ }
}

function connection() {
  return typeof navigator === 'undefined' ? undefined : (navigator as Navigator & {
    connection?: { saveData?: boolean; effectiveType?: string }
  }).connection
}
function preloadLimit() {
  const net = connection()
  if (net?.saveData || net?.effectiveType === 'slow-2g' || net?.effectiveType === '2g') return 0
  return net?.effectiveType === '3g' ? 1 : MAX_PRELOADS
}
export function preferredStoryAudioFormat(): StoryAudioFormat {
  return 'mp31'
}

const hosts = new Set<string>()
function preconnect(url: string) {
  if (typeof document === 'undefined') return
  let origin: string
  try { origin = new URL(url).origin } catch { return }
  if (hosts.has(origin) || hosts.size >= 6) return
  hosts.add(origin)
  const link = document.createElement('link')
  link.rel = 'preconnect'
  link.href = origin
  document.head.append(link)
}

type UrlEntry = { expires: number; promise: Promise<string>; url?: string }
type Job = { id: string; format: StoryAudioFormat; entry: UrlEntry; resolve: (url: string) => void; reject: (reason: unknown) => void; priority: number }
const urls = new Map<string, UrlEntry>()
const jobs = new Map<string, Job>()
const batches = new Set<AbortController>()
let scheduled = false
let inFlight = 0
let generation = 0
const urlKey = (id: string, format: StoryAudioFormat) => format + ':' + id

function scheduleBatch() {
  if (scheduled || inFlight >= 2 || !jobs.size) return
  // Keep a second request slot available for the current Story, not speculative work.
  if (inFlight === 1 && ![...jobs.values()].some(job => job.priority === 3)) return
  scheduled = true
  queueMicrotask(() => { scheduled = false; flushBatch() })
}

function flushBatch() {
  if (inFlight >= 2 || !jobs.size) return
  const sorted = [...jobs.values()].sort((a, b) => b.priority - a.priority)
  if (inFlight === 1 && sorted[0].priority < 3) return
  const format = sorted[0].format
  const batch = sorted.filter(job => job.format === format).slice(0, MAX_BATCH)
  for (const job of batch) jobs.delete(urlKey(job.id, job.format))
  ++inFlight
  const epoch = generation
  const controller = new AbortController()
  batches.add(controller)
  const timer = setTimeout(() => controller.abort(), 8000)
  preconnect('https://api.jamendo.com')
  void resolveStoryMusicBatch(batch.map(job => job.id), controller.signal, format).then(result => {
    for (const job of batch) {
      const key = urlKey(job.id, format)
      const url = result.get(job.id)
      if (url && epoch === generation) {
        if (urls.get(key) === job.entry) {
          job.entry.url = url
          job.entry.expires = Date.now() + TTL
        }
        preconnect(url)
        job.resolve(url)
      } else {
        if (urls.get(key) === job.entry) urls.delete(key)
        job.reject(new Error('Jamendo track unavailable'))
      }
    }
  }).catch(error => {
    for (const job of batch) {
      const key = urlKey(job.id, format)
      if (urls.get(key) === job.entry) urls.delete(key)
      job.reject(error)
    }
  }).finally(() => {
    clearTimeout(timer)
    batches.delete(controller)
    --inFlight
    scheduleBatch()
  })
  scheduleBatch()
}

function getUrl(id: string, format: StoryAudioFormat, priority: number): UrlEntry {
  const key = urlKey(id, format)
  const cached = urls.get(key)
  if (cached && cached.expires > Date.now()) {
    const queued = jobs.get(key)
    if (queued) { queued.priority = Math.max(queued.priority, priority); scheduleBatch() }
    return cached
  }
  let resolve!: Job['resolve'], reject!: Job['reject']
  const promise = new Promise<string>((yes, no) => { resolve = yes; reject = no })
  const entry: UrlEntry = { expires: Infinity, promise }
  urls.set(key, entry)
  jobs.set(key, { id, format, entry, resolve, reject, priority })
  while (jobs.size > MAX_QUEUED) {
    const [victimKey, victim] = [...jobs.entries()].sort((a, b) => a[1].priority - b[1].priority)[0]
    jobs.delete(victimKey)
    if (urls.get(victimKey) === victim.entry) urls.delete(victimKey)
    victim.reject(new Error('Story audio preload superseded'))
  }
  // Do not evict an in-flight request: all consumers of that track share it.
  for (const [oldKey, oldEntry] of urls) {
    if (urls.size <= MAX_URLS) break
    if (oldEntry.url) urls.delete(oldKey)
  }
  void promise.catch(() => {})
  scheduleBatch()
  return entry
}

type Prepared = {
  audio: HTMLAudioElement
  ready: Promise<void>
  dispose: () => void
  expires: number
  key: string
  priority: number
}
const pool = new Map<string, Prepared>()
const poolExpiry = new Map<Prepared, ReturnType<typeof setTimeout>>()
const keyOf = (music: StoryMusic, format: StoryAudioFormat) => JSON.stringify([music.trackId, music.start, format])
let player: HTMLAudioElement | undefined
let active: Prepared | undefined
let handoff: { entry: Prepared; timer: ReturnType<typeof setTimeout> } | undefined

function clearAudio(audio: HTMLAudioElement) {
  audio.pause()
  audio.removeAttribute('src')
  audio.load()
}

function prepare(music: StoryMusic, format: StoryAudioFormat, audio: HTMLAudioElement, priority: number): Prepared {
  const key = keyOf(music, format)
  const source = getUrl(music.trackId, format, priority)
  audio.preload = 'auto'
  let disposed = false
  function seek() {
    if (!disposed && audio.currentTime === 0 && Number.isFinite(music.start)) audio.currentTime = Math.max(0, music.start)
  }
  audio.addEventListener('loadedmetadata', seek, { once: true })
  function assign(url: string) {
    if (disposed) return
    if (audio.getAttribute('src') !== url) audio.src = url
    seek()
  }
  const ready = source.url ? (assign(source.url), Promise.resolve()) : source.promise.then(assign)
  void ready.catch(() => {})
  return { key, audio, ready, priority, expires: Date.now() + TTL, dispose: () => {
    if (disposed) return
    disposed = true
    audio.removeEventListener('loadedmetadata', seek)
    if (audio !== player || (active?.key === key && active.audio === audio)) clearAudio(audio)
  } }
}

function forgetWarm(key: string, entry: Prepared) {
  pool.delete(key)
  clearTimeout(poolExpiry.get(entry))
  poolExpiry.delete(entry)
}
function remove(key: string, entry: Prepared) {
  if (pool.get(key) !== entry) return
  forgetWarm(key, entry)
  entry.dispose()
}

export function invalidateStoryAudio(trackId: string) {
  for (const format of ['mp31', 'mp32'] as const) {
    const key = urlKey(trackId, format)
    const job = jobs.get(key)
    if (job) { jobs.delete(key); job.reject(new Error('Story audio invalidated')) }
    urls.delete(key)
  }
  for (const [key, entry] of pool) {
    if ((JSON.parse(key) as [string, number, string])[0] === trackId) remove(key, entry)
  }
}

/** Visible/neighbor work never evicts a more important warm track. Data Saver disables speculative media. */
export function preloadStoryAudio(music: StoryMusic | undefined, priority: Priority = 'visible') {
  if (!music || music.provider !== 'jamendo' || !music.trackId || typeof Audio === 'undefined' || readStoryMuted()) return
  const limit = preloadLimit()
  if (limit === 0) return
  const format = preferredStoryAudioFormat()
  const key = keyOf(music, format)
  if (active?.key === key) return
  const cached = pool.get(key)
  if (cached && cached.expires > Date.now() && !cached.audio.error) {
    cached.priority = Math.max(cached.priority, rank[priority])
    return
  }
  if (cached) remove(key, cached)
  for (const [oldKey, entry] of pool) if (entry.expires <= Date.now() || entry.audio.error) remove(oldKey, entry)
  while (pool.size >= limit) {
    const victim = [...pool.entries()].sort((a, b) => a[1].priority - b[1].priority)[0]
    if (victim[1].priority > rank[priority] || (priority === 'visible' && victim[1].priority === rank[priority])) return
    remove(victim[0], victim[1])
  }
  const entry = prepare(music, format, new Audio(), rank[priority])
  pool.set(key, entry)
  poolExpiry.set(entry, setTimeout(() => remove(key, entry), TTL))
  void entry.ready.catch(() => remove(key, entry))
}

/** Release only speculative work when a card leaves the viewport. */
export function releaseVisibleStoryAudio(music: StoryMusic | undefined) {
  if (!music) return
  const key = keyOf(music, preferredStoryAudioFormat())
  const entry = pool.get(key)
  if (entry?.priority === rank.visible) remove(key, entry)
}

/** The active player persists across stories; the first open can adopt a buffered element. */
function acquire(music: StoryMusic, format: StoryAudioFormat): Prepared {
  const key = keyOf(music, format)
  if (active) release(active)
  const warmed = pool.get(key)
  if (!player && warmed && warmed.expires > Date.now() && !warmed.audio.error) {
    forgetWarm(key, warmed)
    player = warmed.audio
    active = warmed
    return warmed
  }
  if (warmed?.audio.error) {
    remove(key, warmed)
    invalidateStoryAudio(music.trackId)
  }
  player ??= new Audio()
  const entry = prepare(music, format, player, 3)
  active = entry
  // Keep the warm element until the player has taken over its URL.
  if (warmed) void entry.ready.then(() => remove(key, warmed)).catch(() => remove(key, warmed))
  return entry
}
function release(entry: Prepared) {
  if (active !== entry) return
  entry.dispose()
  active = undefined
}
function cancelHandoff() {
  if (!handoff) return
  clearTimeout(handoff.timer)
  release(handoff.entry)
  handoff = undefined
}
function lease(entry: Prepared): Prepared {
  return { ...entry, dispose: () => release(entry) }
}

export function takeStoryAudio(music: StoryMusic, format = preferredStoryAudioFormat()): Prepared {
  if (handoff?.entry.key === keyOf(music, format)) {
    const entry = handoff.entry
    clearTimeout(handoff.timer)
    handoff = undefined
    return lease(entry)
  }
  cancelHandoff()
  return lease(acquire(music, format))
}

/** Claim the persistent player in the actual click, not after an asynchronous React render. */
export function startPreparedStoryAudio(music: StoryMusic | undefined) {
  if (!music || music.provider !== 'jamendo' || readStoryMuted()) return
  const format = preferredStoryAudioFormat()
  const key = keyOf(music, format)
  if (active && !handoff) return
  cancelHandoff()
  const warm = pool.get(key)
  const cached = urls.get(urlKey(music.trackId, format))
  if (!warm?.audio.getAttribute('src') && (!cached?.url || cached.expires <= Date.now())) return
  const entry = acquire(music, format)
  if (entry.audio.getAttribute('src')) void entry.audio.play().catch(() => {})
  handoff = { entry, timer: setTimeout(cancelHandoff, 500) }
}

export function clearStoryAudioRuntime() {
  ++generation
  cancelHandoff()
  if (active) release(active)
  for (const [key, entry] of pool) remove(key, entry)
  for (const job of jobs.values()) job.reject(new Error('Story audio reset'))
  jobs.clear()
  for (const controller of batches) controller.abort()
  urls.clear()
  player = undefined
}

if (import.meta.hot) import.meta.hot.dispose(clearStoryAudioRuntime)
