import type { CallRequest } from '../lib/calls'
import { translateAmbient } from './ambientTranslation'

export type Preview = { original: string; target: string; translation: string }
type Job = { original: string; target: string; controller: AbortController; promise: Promise<string> }

/** One speculative translation in flight, coalesced to the newest recognition
 * text. A confirmed result can reuse an exact speculative result. */
export class LiveTranslationPreview {
  private desired: { original: string; target: string } | null = null
  private active: Job | null = null
  private cached: Preview | null = null
  private timer: ReturnType<typeof setTimeout> | undefined
  private lastStart = 0

  constructor(private request: CallRequest, private onPreview: (value: Preview | null) => void, private canRequest: () => boolean) {}

  offer(original: string, target: string) {
    original = original.trim()
    if (!original) { this.reset(); return }
    if (this.desired?.original === original && this.desired.target === target) return
    this.desired = { original, target }
    if (this.cached && (this.cached.target !== target || !original.startsWith(this.cached.original))) {
      this.cached = null
      this.onPreview(null)
    }
    this.schedule()
  }

  private schedule() {
    if (this.active || this.timer !== undefined || !this.desired) return
    // Brief first debounce; subsequent speculative requests at most once/900ms.
    this.timer = setTimeout(() => {
      this.timer = undefined
      const desired = this.desired
      if (!desired || this.active || !this.canRequest()) return
      if (this.cached?.original === desired.original && this.cached.target === desired.target) return
      const controller = new AbortController()
      this.lastStart = Date.now()
      const timeout = setTimeout(() => controller.abort(), 8000)
      const promise = translateAmbient(this.request, desired.original, desired.target, controller.signal)
        .finally(() => clearTimeout(timeout))
      const job: Job = { ...desired, controller, promise }
      this.active = job
      void promise.then(translation => {
        if (this.active !== job || controller.signal.aborted) return
        if (this.desired?.target === job.target && this.desired.original.startsWith(job.original)) {
          this.cached = { original: job.original, target: job.target, translation }
          this.onPreview(this.cached)
        }
      }).catch(() => {}).finally(() => {
        if (this.active !== job) return
        this.active = null
        if (this.desired && (this.desired.original !== job.original || this.desired.target !== job.target)) this.schedule()
      })
    }, Math.max(250, 900 - (Date.now() - this.lastStart)))
  }

  /** Only exact text + target can be promoted to a final translation. */
  take(original: string, target: string): { promise: Promise<string>; abort: () => void } | undefined {
    const cached = this.cached
    const job = this.active
    if (job && job.original === original && job.target === target && !job.controller.signal.aborted) {
      this.active = null
      this.reset()
      return { promise: job.promise, abort: () => job.controller.abort() }
    }
    this.reset()
    if (cached?.original === original && cached.target === target) {
      return { promise: Promise.resolve(cached.translation), abort: () => {} }
    }
    return undefined
  }

  reset(notify = true) {
    clearTimeout(this.timer)
    this.timer = undefined
    this.desired = null
    this.active?.controller.abort()
    this.active = null
    this.cached = null
    if (notify) this.onPreview(null)
  }
}
