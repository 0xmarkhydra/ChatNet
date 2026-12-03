import { SessionResponseCache, SessionCacheInvalidatedError, mutationTags } from '../../shared/lib/sessionCache'
import { useLayoutEffect, useMemo, useRef, type RefObject } from 'react'
import { useLatest } from '../../shared/hooks/useLatest'
import type { Session, createSessionClient } from '../../features/auth/lib/session'

type Options = {
  responseCache: RefObject<SessionResponseCache>
  session: Session | null
  sessionRef: RefObject<Session | null>
  sessionClient: ReturnType<typeof createSessionClient>
}

export function useApiRequest({
  responseCache,
  session,
  sessionRef,
  sessionClient,
}: Options) {
  const pendingRequests = useRef(new Set<symbol>())
  const mutationRequests = useRef(new Map<string, Promise<Response>>())
  // A new account visit must not reuse in-flight responses from an earlier A → B → A visit.
  const visit = useMemo(() => ({ sessionId: session?.sessionId, userId: session?.user.id }),
    [session?.sessionId, session?.user.id])
  const latestVisit = useLatest(visit)
  useLayoutEffect(() => { mutationRequests.current.clear() }, [visit])

  async function apiFetch(path: string, init: RequestInit = {}, warm = false) {
    const sessionId = session?.sessionId
    const belongsToVisit = () => latestVisit.current === visit &&
      sessionRef.current?.sessionId === sessionId && sessionRef.current?.user.id === session?.user.id
    const write = !['GET', 'HEAD'].includes((init.method || 'GET').toUpperCase())
    if (!belongsToVisit()) {
      if (write) return Response.json({ error: 'Phiên đăng nhập đã thay đổi.' }, { status: 503 })
      throw new Error('Phiên đăng nhập đã thay đổi.')
    }
    const key = JSON.stringify([sessionId, path, init.method, init.body])
    // Binary bodies serialize to {}, so never deduplicate image uploads by JSON representation.
    const dedupeWrite = write && (init.body == null || typeof init.body === 'string')
    const existing = dedupeWrite && mutationRequests.current.get(key)
    if (existing) {
      const response = await existing
      return belongsToVisit() ? response.clone() : Response.json({ error: 'Phiên đăng nhập đã thay đổi.' }, { status: 503 })
    }
    const cacheScope = sessionId ? `${session?.user.id}:${sessionId}` : ''
    responseCache.current.setScope(cacheScope)
    if (write) responseCache.current.invalidate(mutationTags(path))
    const method = (init.method || 'GET').toUpperCase()
    const warmChat = method === 'GET' && init.signal && !init.headers && !init.cache && /^\/api\/conversations\/\d+\/(channels|messages)(\?|$)/.test(path)
      ? responseCache.current.consumeWarm(cacheScope, path, init.signal) : undefined
    // A read receipt or another mutation can invalidate a warm response while
    // navigation is in progress. The current visit should fetch fresh data,
    // not report that cache housekeeping was a network failure.
    const operation = warmChat?.catch(error => {
      if (error instanceof SessionCacheInvalidatedError && belongsToVisit() && !init.signal?.aborted) return performRequest()
      throw error
    }) ?? (method === 'GET' && !init.signal && !init.headers && init.cache !== 'no-store'
      ? responseCache.current.read(cacheScope, path, performRequest, init.cache === 'reload' || init.cache === 'no-cache', warm)
      : performRequest())
    if (dedupeWrite) mutationRequests.current.set(key, operation)

    try {
      const response = await operation
      if (!belongsToVisit()) throw new Error('Phiên đăng nhập đã thay đổi.')
      return response.clone()
    }
    finally { if (dedupeWrite && mutationRequests.current.get(key) === operation) mutationRequests.current.delete(key) }

    async function performRequest() {
      const mutation = write && path !== '/api/profile/note' && !/\/(read|translate|presign|subscription|bundle)$/.test(path)
        && !/^\/api\/conversations\/\d+\/(category|messages)$/.test(path)
      const request = Symbol(path)
      if (mutation) {
        pendingRequests.current.add(request)
      }
      try {
        const response = await sessionClient.request(path, {
          ...init, signal: init.signal || AbortSignal.timeout(30_000),
        }, sessionId)
        // Consume the body before releasing pending state or accepting a stale session.
        await response.clone().text()
        if (!belongsToVisit()) throw new Error('Phiên đăng nhập đã thay đổi.')
        if (write && response.ok) responseCache.current.invalidate(mutationTags(path))
        return response
      } catch (error) {
        if (!write) throw error
        const message = error instanceof Error && error.message === 'Phiên đăng nhập đã thay đổi.'
          ? error.message
          : 'Chưa xác nhận được kết quả. Kiểm tra dữ liệu trước khi thử lại.'
        return Response.json({ error: message }, { status: 503 })
      } finally {
        if (write && belongsToVisit()) responseCache.current.invalidate(mutationTags(path))
        pendingRequests.current.delete(request)
      }
    }
  }


  return {
    apiFetch,
    prefetchChat: (path: string) => apiFetch(path, {}, true),
    pendingRequests,
    mutationRequests,
  }
}