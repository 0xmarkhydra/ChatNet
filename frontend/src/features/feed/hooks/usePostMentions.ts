import { feedNotificationUpdatedEvent } from '../lib/feedNotificationEvents'
import { useEffect, useMemo, useRef } from 'react'
import { createOpenMentionPost } from '../utils/createOpenMentionPost'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { ApiRequest } from '../../../shared/types/api'
import type { PostMentionNotification } from '../utils/postMentionNotifications'

type Options = {
  sessionId: string | null
  notificationsTab: boolean
  apiFetch: ApiRequest
  onReadError: (message: string) => void
  openPost: Omit<Parameters<typeof createOpenMentionPost>[0], 'isCurrentMentionVisit' | 'apiFetch' | 'readPostMention'>
}

/** Owns account-scoped mention polling and read acknowledgement. */
export function usePostMentions({ sessionId, notificationsTab, apiFetch, onReadError, openPost }: Options) {
  const [mentions, setMentions] = useScopedState<PostMentionNotification[]>(sessionId, [])
  const requestRef = useLatest(apiFetch)
  const errorRef = useLatest(onReadError)
  const visit = useMemo(() => ({ sessionId }), [sessionId])
  const visitRef = useLatest(visit)
  const mounted = useRef(false)
  const mutationRevision = useRef(0)
  useEffect(() => {
    mounted.current = true
    return () => { mounted.current = false }
  }, [])
  const isCurrentVisit = () => mounted.current && visitRef.current === visit && Boolean(visit.sessionId)

  useEffect(() => {
    if (!sessionId) return
    let active = true
    let refreshing = false
    let queued = false
    const controller = new AbortController()
    const refresh = async () => {
      if (!active) return
      if (refreshing) { queued = true; return }
      refreshing = true
      const revision = mutationRevision.current
      try {
        const response = await requestRef.current('/api/feed/mentions', {
          signal: controller.signal, cache: 'no-store',
        })
        if (!response.ok) return
        const items: unknown = await response.json()
        if (!active || !Array.isArray(items) || revision !== mutationRevision.current) return
        setMentions(items.filter((item): item is PostMentionNotification =>
          item && Number.isSafeInteger(item.id) && Number.isSafeInteger(item.postId)
          && typeof item.author === 'string' && typeof item.createdAt === 'string'))
      } catch {
        // Network failures should not erase a previously received mention list.
      } finally {
        refreshing = false
        if (active && queued) { queued = false; void refresh() }
      }
    }
    const onVisible = () => {
      if (document.visibilityState === 'visible') void refresh()
    }
    void refresh()
    const timer = window.setInterval(() => void refresh(), notificationsTab ? 12_000 : 30_000)
    document.addEventListener('visibilitychange', onVisible)
    window.addEventListener('chatnet:sse-reconnected', refresh)
    window.addEventListener('chatnet:privacy-updated', refresh)
    window.addEventListener(feedNotificationUpdatedEvent, refresh)
    return () => {
      active = false
      controller.abort()
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', onVisible)
      window.removeEventListener('chatnet:sse-reconnected', refresh)
      window.removeEventListener('chatnet:privacy-updated', refresh)
      window.removeEventListener(feedNotificationUpdatedEvent, refresh)
    }
  }, [sessionId, notificationsTab, setMentions, requestRef])

  async function manageNotification(id: number | null, action: 'read' | 'unread' | 'hide') {
    if (!isCurrentVisit() || (id === null && action !== 'read')) return
    const path = id === null ? '/api/feed/mentions/read-all' : `/api/feed/mentions/${id}/${action}`
    try {
      const response = await apiFetch(path, { method: 'POST' })
      if (!response.ok) throw new Error('notification update failed')
      if (!isCurrentVisit()) return
      mutationRevision.current++
      const readAt = new Date().toISOString()
      setMentions(current => action === 'hide' ? current.filter(item => item.id !== id)
        : current.map(item => id === null || item.id === id
          ? { ...item, readAt: action === 'read' ? item.readAt || readAt : null } : item))
      window.dispatchEvent(new Event(feedNotificationUpdatedEvent))
    } catch {
      if (isCurrentVisit()) errorRef.current('Không đánh dấu được thông báo. Vui lòng thử lại.')
    }
  }

  async function readPostMention(id: number) {
    const mention = mentions.find(item => item.id === id)
    if (mention && !mention.readAt) await manageNotification(id, 'read')
  }

  const openMentionPost = (mention: PostMentionNotification) =>
    createOpenMentionPost({ ...openPost, apiFetch, isCurrentMentionVisit: isCurrentVisit, readPostMention })(mention)
  return { mentions, readPostMention, manageNotification, openMentionPost }
}
