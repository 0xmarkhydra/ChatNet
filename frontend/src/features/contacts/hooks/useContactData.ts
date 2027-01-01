import { useCallback, useEffect, useMemo, useRef } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { Tab } from '../../../shared/types/navigation'
import type { ApiRequest, AppDataContext } from '../../../shared/types/api'
import type { useBlockedUsers } from './useBlockedUsers'
import type { useFriendSearch } from './useFriendSearch'
import { useFriendSearchRequests } from './useFriendSearchRequests'
import type { FriendConnection } from '../types'
import { listFriendRequests, listContactMetadata, listFriends } from '../api/contacts'
import { toContactMetadataIndex } from '../utils/contactMetadata'
import { useEntityStore } from '../../../shared/context/EntityStoreContext'
import { LiveContacts } from '../api/liveContacts'
type Options = AppDataContext
export function useContactData({
  session,
  sessionRef,
  apiFetch,
}: Options) {
  const scope = session?.sessionId || ''
  const entityStore = useEntityStore()
  const live = useMemo(() => entityStore ? new LiveContacts(entityStore) : null, [entityStore])
  const [friends, setFriends] = useScopedState<FriendConnection[]>(scope, [])
  const [friendRequests, setFriendRequests] = useScopedState<FriendConnection[]>(scope, [])
  const [contactMetadata, setContactMetadata] = useScopedState<Record<number, { nickname: string; note: string; favorite: boolean }>>(scope, {})
  const applySavedContactMetadata = useCallback((id: number, metadata: { nickname: string; note: string; favorite: boolean }) => {
    setContactMetadata(current => ({ ...current, [id]: metadata }))
  }, [setContactMetadata])
  const friendSyncRequest = useRef(0)
  const [friendSyncSessionId, setFriendSyncSessionId] = useScopedState(scope, '')
  const [friendSyncError, setFriendSyncError] = useScopedState(scope, '')
  const [friendSyncBusy, setFriendSyncBusy] = useScopedState(scope, false)
  const liveProjection = useRef<LiveContacts | null>(null)
  const schedulePresenceExpiry = useRef<(() => void) | null>(null)
  const publishLive = useCallback(() => {
    if (!live) return
    const { friends, metadata } = live.project()
    setFriends(friends)
    setContactMetadata(metadata)
    liveProjection.current = live
    schedulePresenceExpiry.current?.()
  }, [live, setFriends, setContactMetadata])

  const friendSyncFlight = useRef<{ sessionId: string; revision: number; promise: Promise<void>; pendingRevision?: number } | null>(null)
  const friendSyncAbort = useRef<AbortController | null>(null)
  useEffect(() => () => {
    friendSyncAbort.current?.abort()
  }, [scope])
  const clearFriendConnections = useCallback(() => {
    friendSyncAbort.current?.abort()
    ++friendSyncRequest.current
    liveProjection.current = null
    schedulePresenceExpiry.current?.()
    setFriends([])
    setFriendRequests([])
    setContactMetadata({})
    setFriendSyncSessionId('')
    setFriendSyncError('')
    setFriendSyncBusy(false)
  }, [
    setFriends, setFriendRequests, setContactMetadata,
    setFriendSyncSessionId, setFriendSyncError, setFriendSyncBusy,
  ])

  async function refreshFriendConnections() {
    const sessionId = sessionRef.current?.sessionId
    if (!sessionId) return
    const active = friendSyncFlight.current
    if (active?.sessionId === sessionId && active.revision === friendSyncRequest.current) return active.promise
    const promise = fetchFriendConnections()
    const flight: NonNullable<typeof friendSyncFlight.current> = { sessionId, revision: friendSyncRequest.current, promise }
    friendSyncFlight.current = flight
    try { await promise }
    finally {
      if (friendSyncFlight.current === flight) {
        friendSyncFlight.current = null
        const appliedRevision = entityStore?.getRevision('contact:all')
        // A gap received during this flight may still be ahead of its catch-up response.
        // Only an observed newer event can schedule another read; no automatic retry loop.
        if (flight.pendingRevision !== undefined && appliedRevision !== undefined &&
          flight.pendingRevision > appliedRevision && entityStore && !entityStore.isClosed &&
          sessionRef.current?.sessionId === sessionId && flight.revision === friendSyncRequest.current &&
          !friendSyncAbort.current?.signal.aborted) {
          void refreshRef.current()
        }
      }
    }
  }
  async function fetchFriendConnections() {
    const sessionId = session?.sessionId
    if (!sessionId) return
    friendSyncAbort.current?.abort()
    const controller = new AbortController()
    friendSyncAbort.current = controller
    const request = ++friendSyncRequest.current
    setFriendSyncBusy(true)
    try {
      // Load the primary friend list independently. A slow or unavailable
      // requests/metadata endpoint must not delay friends on mobile.
      const isCurrent = () =>
        !controller.signal.aborted && sessionRef.current?.sessionId === sessionId && request === friendSyncRequest.current
      void listFriendRequests(apiFetch, controller.signal)
        .then(async (response) => {
          if (!response.ok) return
          const items: unknown = await response.json().catch(() => null)
          if (isCurrent() && Array.isArray(items)) setFriendRequests(items as FriendConnection[])
        }).catch(() => undefined)
      if (live && await live.sync(apiFetch, controller.signal)) {
        if (!isCurrent()) return
        publishLive()
        setFriendSyncSessionId(sessionId)
        setFriendSyncError('')
        return
      }
      if (!isCurrent()) return
      void listContactMetadata(apiFetch, controller.signal)
        .then(async (response) => {
          if (!response.ok) return
          const records: unknown = await response.json().catch(() => null)
          if (!isCurrent()) return
          const nextMetadata = toContactMetadataIndex(records)
          if (nextMetadata) setContactMetadata(nextMetadata)
        }).catch(() => undefined)
      const friendsResponse = await listFriends(apiFetch, controller.signal)
      if (!isCurrent()) return
      if (!friendsResponse.ok) {
        throw new Error('Không thể tải danh sách bạn bè. Kiểm tra kết nối và thử lại.')
      }
      const nextFriends: unknown = await friendsResponse.json()
      if (!Array.isArray(nextFriends)) throw new Error('Dữ liệu bạn bè từ máy chủ không hợp lệ.')
      if (!isCurrent()) return
      liveProjection.current = null
      schedulePresenceExpiry.current?.()
      setFriends(nextFriends as FriendConnection[])
      setFriendSyncSessionId(sessionId)
      setFriendSyncError('')
    } catch (error) {
      if (!controller.signal.aborted && sessionRef.current?.sessionId === sessionId && request === friendSyncRequest.current) {
        setFriendSyncError(error instanceof Error ? error.message : 'Chưa tải được danh sách bạn bè.')
      }
    } finally {
      if (!controller.signal.aborted && sessionRef.current?.sessionId === sessionId && request === friendSyncRequest.current) setFriendSyncBusy(false)
    }
  }

  const refreshRef = useLatest(refreshFriendConnections)
  useEffect(() => {
    if (!live || !scope || !entityStore) return
    const presenceAbort = new AbortController()
    let presenceInFlight = false
    let presencePending = false
    const isCurrent = () => !presenceAbort.signal.aborted &&
      sessionRef.current?.sessionId === scope && !entityStore.isClosed &&
      entityStore.getRevision('contact:all') !== undefined

    // One local deadline per projection; no additional network reads.
    let expiryTimer: ReturnType<typeof setTimeout> | undefined
    const scheduleExpiry = () => {
      if (expiryTimer !== undefined) clearTimeout(expiryTimer)
      expiryTimer = undefined
      if (!isCurrent() || liveProjection.current !== live) return
      const deadline = live.nextPresenceExpiry()
      if (deadline === undefined) return
      expiryTimer = setTimeout(() => {
        expiryTimer = undefined
        if (!isCurrent() || liveProjection.current !== live) return
        live.expirePresence()
        setFriends(current => live.projectPresence(current))
        scheduleExpiry()
      }, Math.max(0, deadline - Date.now()))
    }
    schedulePresenceExpiry.current = scheduleExpiry
    scheduleExpiry()

    const refreshPresence = async () => {
      if (!isCurrent()) return
      if (presenceInFlight) {
        presencePending = true
        return
      }
      presenceInFlight = true
      try {
        const response = await listFriends(apiFetch, presenceAbort.signal)
        if (!response.ok) return
        const friends: unknown = await response.json()
        if (!isCurrent() || !Array.isArray(friends)) return
        if (live.updatePresence(friends)) setFriends(current => live.projectPresence(current))
        scheduleExpiry()
      } catch {
        // A failed presence read must not discard the current contacts.
      } finally {
        presenceInFlight = false
        if (presencePending) {
          presencePending = false
          void refreshPresence()
        }
      }
    }

    const onUpdate = (event: Event) => {
      const detail = (event as CustomEvent<{ sessionId: string; data: string }>).detail
      if (detail?.sessionId !== scope || sessionRef.current?.sessionId !== scope) return
      let update: Record<string, unknown>
      try { update = JSON.parse(detail.data) as Record<string, unknown> } catch { return }
      if (update.type === 'contacts.changed' || update.type === 'contacts.resync') {
        if (live.receive(update)) publishLive()
        else if (entityStore.getRevision('contact:all') !== undefined) {
          const active = friendSyncFlight.current
          const revision = update.revision
          if (active?.sessionId === scope && active.revision === friendSyncRequest.current &&
            typeof revision === 'number' && Number.isSafeInteger(revision) && revision >= 0) {
            active.pendingRevision = Math.max(active.pendingRevision ?? 0, revision)
          }
          void refreshRef.current()
        }
      } else if (update.type === 'presence.changed') {
        void refreshPresence()
      }
    }
    const onReconnect = () => {
      if (entityStore?.getRevision('contact:all') !== undefined) void refreshRef.current()
    }
    window.addEventListener('chatnet:realtime-update', onUpdate)
    window.addEventListener('chatnet:sse-reconnected', onReconnect)
    return () => {
      presenceAbort.abort()
      if (expiryTimer !== undefined) clearTimeout(expiryTimer)
      if (schedulePresenceExpiry.current === scheduleExpiry) schedulePresenceExpiry.current = null
      window.removeEventListener('chatnet:realtime-update', onUpdate)
      window.removeEventListener('chatnet:sse-reconnected', onReconnect)
    }
  }, [live, scope, sessionRef, entityStore, apiFetch, publishLive, setFriends, refreshRef])

  return {
    friends,
    setFriends,
    friendRequests,
    setFriendRequests,
    contactMetadata,
    setContactMetadata,
    applySavedContactMetadata,
    friendSyncRequest,
    friendSyncSessionId,
    friendSyncError,
    friendSyncBusy,
    clearFriendConnections,
    refreshFriendConnections,
  }
}

type SurfaceOptions = {
  token?: string
  sessionId?: string
  apiFetch: ApiRequest
  tab: Tab
  desktopSection: 'groups' | 'calls' | null
  newChatMode: string
  chatFriendId?: number
  data: Pick<ReturnType<typeof useContactData>, 'refreshFriendConnections' | 'clearFriendConnections'>
  blocked: Pick<ReturnType<typeof useBlockedUsers>, 'setBlockedUsers' | 'setBlockedOpen' | 'setBlockedError'>
  search: Pick<ReturnType<typeof useFriendSearch>, 'friendQuery' | 'friendSearchRetry' | 'setFriendResults' | 'setFriendSearching' | 'setFriendSearchError'>
}

export function useContactSurfaceLifecycle({
  token, sessionId, apiFetch, tab, desktopSection, newChatMode, chatFriendId,
  data, blocked, search,
}: SurfaceOptions) {
  const { refreshFriendConnections, clearFriendConnections } = data
  const { setBlockedUsers, setBlockedOpen, setBlockedError } = blocked
  const refreshRef = useLatest(refreshFriendConnections)
  useEffect(() => {
    if (!token) {
      clearFriendConnections()
      setBlockedUsers([])
      setBlockedOpen(false)
      setBlockedError('')
      return
    }
    if (tab === 'contacts' || (tab === 'chat' && desktopSection === 'calls') ||
      newChatMode === 'friends' || newChatMode === 'group' || chatFriendId) {
      void refreshRef.current()
    }
  }, [token, tab, desktopSection, newChatMode, chatFriendId, refreshRef,
    clearFriendConnections, setBlockedUsers, setBlockedOpen, setBlockedError])

  useFriendSearchRequests({
    sessionToken: token, sessionId, apiFetch, tab, desktopSection, newChatMode,
    ...search,
  })
}
