import { useEffect, useState } from 'react'
import type { ApiRequest } from '../../../shared/types/api'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { FriendSearchResult } from '../../contacts'
import { useUiTranslation } from '@/shared/i18n/locale'
import { DiscoveryError, discoveryErrorKey, listExplorePeople } from '../api/explore'

export function useExplorePeople(request: ApiRequest, active: boolean) {
  const t = useUiTranslation()
  const requestRef = useLatest(request)
  const [attempt, setAttempt] = useState(0)
  const [result, setResult] = useState<{ attempt: number; items: FriendSearchResult[]; error: number | null }>({ attempt: -1, items: [], error: null })
  useEffect(() => {
    if (!active || result.attempt === attempt) return
    const controller = new AbortController()
    void listExplorePeople(requestRef.current, controller.signal).then(
      items => { if (!controller.signal.aborted) setResult({ attempt, items, error: null }) },
      (error: unknown) => { if (!controller.signal.aborted) setResult({ attempt, items: [], error: error instanceof DiscoveryError ? error.status : 0 }) },
    )
    return () => controller.abort()
  }, [active, attempt, requestRef, result.attempt])
  return {
    items: result.items,
    loading: active && result.attempt !== attempt,
    error: result.attempt === attempt && result.error !== null ? t(discoveryErrorKey(result.error) ?? 'discover.peopleFailed') : '',
    retry: () => setAttempt(value => value + 1),
  }
}
