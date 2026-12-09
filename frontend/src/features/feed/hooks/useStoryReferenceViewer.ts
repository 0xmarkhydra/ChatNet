import { useCallback, useEffect, useRef } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest } from '@/shared/types/api'
import { readStoryReferences } from '../api/stories'
import type { Story } from '../types'

type ReferenceState = { status: 'loading' | 'ready' | 'error'; story: Story | null }
const initial: ReferenceState = { status: 'loading', story: null }
const unavailable: ReferenceState = { status: 'ready', story: null }

/** Chat-linked viewers resolve an exact, currently authorized Story independently of Feed pagination. */
export function useStoryReferenceViewer(sessionId: string, storyId: number | null, request: ApiRequest) {
  const scope = storyId === null ? null : sessionId + ':' + storyId
  const [state, setState] = useScopedState<ReferenceState>(scope, initial)
  const latestRequest = useLatest(request)
  const refreshRef = useRef<(() => void) | null>(null)
  const retry = useCallback(() => refreshRef.current?.(), [])

  useEffect(() => {
    if (storyId === null) return
    let alive = true
    let controller: AbortController | undefined
    let expiryTimer: number | undefined
    const clearExpiry = () => { if (expiryTimer !== undefined) window.clearTimeout(expiryTimer); expiryTimer = undefined }
    const refresh = (invalidate = false) => {
      if (!alive) return
      if (invalidate) {
        controller?.abort()
        controller = undefined
        clearExpiry()
        setState(initial)
      }
      if (controller) return
      if (document.visibilityState === 'hidden' || !navigator.onLine) {
        clearExpiry()
        setState({ status: 'error', story: null })
        return
      }
      const attempt = new AbortController()
      controller = attempt
      const current = () => alive && controller === attempt && !attempt.signal.aborted
      void readStoryReferences(latestRequest.current, [storyId], attempt.signal).then(stories => {
        if (!current()) return
        const story = stories.find(item => item.id === storyId &&
          typeof item.author === 'string' && item.author.length > 0 &&
          typeof item.createdAt === 'string' && typeof item.expiresAt === 'string' &&
          Date.parse(item.expiresAt) > Date.now() &&
          (typeof item.text === 'string' || ['image', 'video'].includes(item.attachment?.kind ?? '')))
        clearExpiry()
        if (!story) { setState(unavailable); return }
        setState({ status: 'ready', story })
        const expire = () => {
          const remaining = Date.parse(story.expiresAt) - Date.now()
          if (remaining <= 0) {
            controller?.abort()
            controller = undefined
            setState(unavailable)
          } else expiryTimer = window.setTimeout(expire, Math.min(2_147_483_647, remaining))
        }
        expire()
      }).catch(() => {
        if (!current()) return
        clearExpiry()
        setState({ status: 'error', story: null })
      }).finally(() => { if (controller === attempt) controller = undefined })
    }
    const invalidate = () => refresh(true)
    const poll = window.setInterval(() => refresh(), 12_000)
    refreshRef.current = invalidate
    invalidate()
    window.addEventListener('chatnet:privacy-updated', invalidate)
    window.addEventListener('online', invalidate)
    window.addEventListener('offline', invalidate)
    document.addEventListener('visibilitychange', invalidate)
    return () => {
      alive = false
      refreshRef.current = null
      controller?.abort()
      clearExpiry()
      window.clearInterval(poll)
      window.removeEventListener('chatnet:privacy-updated', invalidate)
      window.removeEventListener('online', invalidate)
      window.removeEventListener('offline', invalidate)
      document.removeEventListener('visibilitychange', invalidate)
    }
  }, [scope, storyId, latestRequest, setState])

  return { ...state, retry }
}
