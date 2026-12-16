import { useEffect, useState } from 'react'
import type { ApiRequest } from '../../../shared/types/api'
import { useLatest } from '../../../shared/hooks/useLatest'

export type FeedTopic = { key: string; name: string; postCount: number; authorCount: number; preference: string }

type Result = { topics: FeedTopic[]; error: boolean }

/** Trending topic strip shared by Feed. Read-only and safe to skip on error. */
export function useFeedTopics(request: ApiRequest, enabled: boolean) {
  const requestRef = useLatest(request)
  const [retry, setRetry] = useState(0)
  // The result belongs to one attempt; a retry reads as loading until it lands.
  const [result, setResult] = useState<{ attempt: number; value: Result } | null>(null)
  const current = result?.attempt === retry ? result.value : null
  useEffect(() => {
    if (!enabled) return
    const controller = new AbortController()
    void Promise.resolve(requestRef.current('/api/feed/topics?limit=8', { signal: controller.signal, cache: 'no-store' })).then(async response => {
      if (!response.ok) throw new Error('topics unavailable')
      const data: unknown = await response.json()
      if (!Array.isArray(data)) throw new Error('invalid topics')
      if (controller.signal.aborted) return
      const topics = data.filter((item): item is FeedTopic => typeof item === 'object' && item !== null &&
        typeof item.key === 'string' && item.key !== '' && typeof item.name === 'string' &&
        typeof item.postCount === 'number' && item.preference !== 'mute')
      setResult({ attempt: retry, value: { topics, error: false } })
    }).catch(() => {
      if (!controller.signal.aborted) setResult({ attempt: retry, value: { topics: [], error: true } })
    })
    return () => controller.abort()
  }, [enabled, retry, requestRef])
  return {
    topics: current?.topics ?? [],
    loading: enabled && current === null,
    error: current?.error ?? false,
    retry: () => setRetry(value => value + 1),
  }
}
