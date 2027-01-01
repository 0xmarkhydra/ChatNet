import type { SessionResponseCache } from '../../shared/lib/sessionCache'
import { useEffect, useRef, type Dispatch, type RefObject, type SetStateAction } from 'react'
import { API } from '../../shared/lib/config'
import { useLatest } from '../../shared/hooks/useLatest'
import { isDesktopBuild } from '../../platform/desktop'
import { notifyDesktopMessage, clearDesktopNotifications, refreshDesktopUnread } from '../../features/chat/hooks/useDesktopNotifications'
import { attachmentLabel } from '../../shared/utils/format'
import { mergeById } from '../../shared/utils/optimistic'
import { canMarkConversationRead } from '../../features/chat/utils/conversationRead'
import { clearPendingSend, loadPendingSend } from '../../features/chat/lib/chatPersistence'
import type { Message, MessageDraft } from '../../features/chat/types'
import { parseRealtimeEvent } from './parseRealtimeEvent'
import { dispatchFeedRealtimeUpdate } from '../../features/feed'
import type { IncomingMessageSound } from '../../features/notifications/lib/incomingSound'
import type { AppDataContext } from '../../shared/types/api'
import type { Tab } from '../../shared/types/navigation'
import type { useConversationData } from '../../features/chat/hooks/useConversationData'
import type { useFeedData } from '../../features/feed/hooks/useFeedData'
import type { useContactData } from '../../features/contacts/hooks/useContactData'

type Options = Omit<AppDataContext, 'setNotice'> &
  Pick<ReturnType<typeof useConversationData>,
    'refreshConversations' | 'reconcileConversationMemberships' | 'revokedConversationIds' |
    'membershipSnapshot' | 'membershipEventSequence' | 'membershipSyncSequence' | 'setConversations'> &
  Pick<ReturnType<typeof useFeedData>, 'refreshPosts' | 'refreshStories'> &
  Pick<ReturnType<typeof useContactData>, 'refreshFriendConnections'> & {
    onCategoryAssignmentChanged: (id: number, categoryId: number | null) => void
    onCategoriesChanged: () => void
    refreshCategoryConversations: () => void
    responseCache: RefObject<SessionResponseCache>
    expireSession: () => void
    checkSession: () => Promise<boolean>
    purgeConversation: (id: number) => void
    activeConversationIdRef: RefObject<number | null>
    activeChannelIdRef: RefObject<number>
    activeConversationTypeRef: RefObject<'group' | 'direct' | null>
    refreshGroupMembers: (id: number) => Promise<void>
    refreshPinnedMessages: (id: number) => Promise<void>
    clearPinnedMessages: () => void
    setMessages: Dispatch<SetStateAction<Message[]>>
    messageChanges: RefObject<Set<number>>
    setTranslations: Dispatch<SetStateAction<Record<number, string>>>
    messageSound: RefObject<IncomingMessageSound | null>
    messageSoundEnabledRef: RefObject<boolean>
    tabRef: RefObject<Tab>
    pendingSend: RefObject<{
      sessionId: string; conversationId: number; signature: string; clientId: string; draft: MessageDraft
    } | null>
    setMessageDrafts: Dispatch<SetStateAction<Record<number, MessageDraft>>>
    messageReceipts: RefObject<Map<string, Message | null>>
    setOutgoingMessage: Dispatch<SetStateAction<Message | null>>
    onMessageConfirmed: (message: Message) => void
  }

export function useAppRealtime({
  onCategoryAssignmentChanged,
  onCategoriesChanged,
  refreshCategoryConversations,
  responseCache,
  expireSession,
  checkSession,
  session,
  sessionRef,
  apiFetch,
  setStatus,
  refreshConversations,
  refreshPosts,
  refreshStories,
  refreshFriendConnections,
  reconcileConversationMemberships,
  purgeConversation,
  revokedConversationIds,
  membershipSnapshot,
  membershipEventSequence,
  membershipSyncSequence,
  activeConversationIdRef,
  activeChannelIdRef,
  activeConversationTypeRef,
  refreshGroupMembers,
  refreshPinnedMessages,
  clearPinnedMessages,
  setMessages,
  messageChanges,
  setTranslations,
  messageSound,
  messageSoundEnabledRef,
  tabRef,
  pendingSend,
  setMessageDrafts,
  messageReceipts,
  setOutgoingMessage,
  setConversations,
  onMessageConfirmed,
}: Options) {
  const replayWindow = useRef<{ sessionId: string; ids: Set<number> } | null>(null)
  // Long-lived SSE/timer listeners need current callbacks without re-subscribing.
  const handlers = useLatest({
    onCategoryAssignmentChanged,
    onCategoriesChanged,
    refreshCategoryConversations,
    expireSession,
    checkSession,
    apiFetch,
    setStatus,
    refreshConversations,
    refreshPosts,
    refreshStories,
    refreshFriendConnections,
    reconcileConversationMemberships,
    purgeConversation,
    refreshGroupMembers,
    refreshPinnedMessages,
    clearPinnedMessages,
    setMessages,
    setTranslations,
    setMessageDrafts,
    setOutgoingMessage,
    setConversations,
    onMessageConfirmed,
  })
  const sessionId = session?.sessionId
  const token = session?.token

  useEffect(() => {
    if (!token || !sessionId || sessionRef.current?.sessionId !== sessionId) return

    void handlers.current.refreshConversations()
    void handlers.current.refreshPosts()
    void handlers.current.refreshStories()

    let active = true
    const isCurrent = () => active && sessionRef.current?.sessionId === sessionId &&
      sessionRef.current.token === token
    // Only join an in-flight scan of the same membership revision. Reconnect
    // and privacy invalidation must start fresh, even if a scan is pending.
    let membershipCheck: { revision: number; sequence: number } | null = null
    const refreshMembership = (force = false) => {
      if (!isCurrent()) return
      const revision = membershipEventSequence.current
      if (!force && membershipCheck?.revision === revision &&
          membershipCheck.sequence === membershipSyncSequence.current) return
      const request = Promise.resolve(handlers.current.reconcileConversationMemberships())
      const check = { revision, sequence: membershipSyncSequence.current }
      membershipCheck = check
      const finish = () => { if (membershipCheck === check) membershipCheck = null }
      void request.then(finish, finish)
    }
    let hasOpened = false
    let hadConnectionError = false
    let lastSSECheckAt = 0
    // EventSource can replay the last delivery after reconnecting. Keep a bounded
    // per-session window so one message ID can never increment unread twice.
    if (replayWindow.current?.sessionId !== sessionId)
      replayWindow.current = { sessionId: sessionId, ids: new Set() }
    const seenMessageIds = replayWindow.current.ids
    let lastFriendPollAt = 0
    const pollFriendsIfStale = () => {
      const now = Date.now()
      if (now - lastFriendPollAt < 60_000) return
      lastFriendPollAt = now
      void handlers.current.refreshFriendConnections()
    }
    const handleUpdate = (event: MessageEvent, update: NonNullable<ReturnType<typeof parseRealtimeEvent>>) => {
      const connectedSession = sessionRef.current
      if (!connectedSession || !isCurrent()) return
      // Other features (calls) share this connection instead of opening their own.
      window.dispatchEvent(new CustomEvent('chatnet:realtime-update', {
        detail: { sessionId, data: (event as MessageEvent).data },
      }))
      if (update.type === 'message' && update.message) {
        const id = update.message.id
        if (seenMessageIds.has(id)) return
        if (seenMessageIds.size >= 4096) {
          const oldest = seenMessageIds.values().next().value
          if (oldest !== undefined) seenMessageIds.delete(oldest)
        }
        seenMessageIds.add(id)
      }
      if (['message', 'message.updated', 'conversation.read', 'conversation.created', 'conversation.removed', 'conversation.updated', 'privacy.updated'].includes(update.type)) {
        refreshDesktopUnread()
        window.dispatchEvent(new Event('chatnet:notification-source-changed'))
      }
      if (update.type === 'privacy.updated' || update.type === 'conversation.removed') clearDesktopNotifications(sessionId)
      if (update.type === 'privacy.updated') {
        // Remove potentially forbidden content immediately; refetch using current access rules.
        responseCache.current.invalidate(['messages', 'conversations', 'friends', 'feed', 'stories', 'profiles', 'notes'])
        handlers.current.setMessages([])
        window.dispatchEvent(new Event('chatnet:privacy-updated'))
        handlers.current.clearPinnedMessages()
        if (activeConversationIdRef.current) void handlers.current.refreshPinnedMessages(activeConversationIdRef.current)
        void handlers.current.refreshConversations()
        void handlers.current.refreshFriendConnections()
        void handlers.current.refreshPosts()
        void handlers.current.refreshStories()
        refreshMembership(true)
        return
      }
      if (update.type === 'travel.updated') {
        if (update.travelScope && ['journal', 'wishes', 'private', 'trips', 'resources', 'posts'].includes(update.travelScope)) {
          window.dispatchEvent(new CustomEvent('chatnet:travel-updated', { detail: { sessionId, scope: update.travelScope } }))
        }
        return
      }
      if (update.type === 'conversation.typing') {
        if (update.senderId && update.senderId !== connectedSession.user.id) {
          window.dispatchEvent(new CustomEvent('chatnet:conversation-typing', {
            detail: {
              conversationId: update.conversationId,
              senderId: update.senderId,
              displayName: update.displayName || '',
            },
          }))
        }
        return
      }
      if (dispatchFeedRealtimeUpdate(update.type, window)) return
      if (update.type === 'group.activity') {
        window.dispatchEvent(new CustomEvent('chatnet:group-activity', { detail: update.conversationId }))
        return
      }
      if (update.type === 'category.updated') {
        if (update.conversationId > 0) {
          responseCache.current.invalidate(['conversations'])
          handlers.current.onCategoryAssignmentChanged(update.conversationId, update.categoryId || null)
          return
        }
        responseCache.current.invalidate(['categories','conversations'])
        handlers.current.onCategoriesChanged()
        void handlers.current.refreshConversations()
        return
      }
      if (update.type === 'friend.updated') {
        responseCache.current.invalidate(['friends','feed','stories','profiles','notes'])
        void handlers.current.refreshFriendConnections()
        return
      }

      if (update.type === 'conversation.removed') {
        responseCache.current.invalidate(['conversations','messages'])
        if (activeConversationIdRef.current === update.conversationId) handlers.current.clearPinnedMessages()
        handlers.current.purgeConversation(update.conversationId)
        handlers.current.refreshCategoryConversations()
        return
      }

      if (update.type === 'conversation.read') responseCache.current.invalidateWarm(['messages'])

      if (update.type === 'pins.updated') {
        if (activeConversationIdRef.current === update.conversationId) {
          void handlers.current.refreshPinnedMessages(update.conversationId)
        }
        return
      }

      if (update.type === 'conversation.created' || update.type === 'conversation.updated') {
        responseCache.current.invalidate(['conversations','messages'])
        window.dispatchEvent(new CustomEvent('chatnet:group-community-updated',{detail:{conversationId:update.conversationId}}))
        revokedConversationIds.current.delete(update.conversationId)
        membershipSnapshot.current?.add(update.conversationId)
        membershipEventSequence.current += 1
        void handlers.current.refreshConversations(update.conversationId)
        handlers.current.refreshCategoryConversations()
        if (activeConversationIdRef.current === update.conversationId) {
          void handlers.current.refreshGroupMembers(update.conversationId)
        }
        return
      }

      if (
        update.type === 'conversation.read' &&
        update.readerId &&
        update.lastReadMessageId &&
        update.readerId !== connectedSession.user.id
      ) {
        if (activeConversationIdRef.current === update.conversationId) {
          handlers.current.setMessages((current) =>
            current.map((message) => {
              if (
                message.senderId !== connectedSession.user.id ||
                message.id > (update.lastReadMessageId || 0)
              ) return message
              const readers = message.readByUserIds || []
              if (readers.includes(update.readerId as number)) return message
              messageChanges.current.add(message.id)
              return { ...message, readByUserIds: [...readers, update.readerId as number] }
            }),
          )
        }
        return
      }

      if (update.type === 'message.updated' && update.message) {
        responseCache.current.invalidate(['messages','conversations'])
        const changed = update.message
        if (activeConversationTypeRef.current === 'group' && activeConversationIdRef.current === changed.conversationId)
          window.dispatchEvent(new CustomEvent('chatnet:group-channel-event',{detail:{type:'updated',message:changed}}))
        messageChanges.current.add(changed.id)
        if ((changed.channelId || 0) === activeChannelIdRef.current && activeConversationIdRef.current === update.conversationId) {
          handlers.current.setMessages((current) => {
            const item = current.find((message) => message.id === changed.id)
            return mergeById(current, {
              ...changed,
              readByUserIds: [...new Set([...(item?.readByUserIds || []), ...(changed.readByUserIds || [])])],
              // The backend now personalizes "mine" for each realtime recipient.
              reactions: changed.reactions || [],
            }).sort((a, b) => a.id - b.id)
          })
          handlers.current.setTranslations((current) => {
            const next = { ...current }
            delete next[changed.id]
            return next
          })
          // Edits and recalls must refresh the preview shown in the pinned banner.
          void handlers.current.refreshPinnedMessages(update.conversationId)
        }
        void handlers.current.refreshConversations()
        handlers.current.refreshCategoryConversations()
        return
      }

      if (update.type === 'message' && update.message) {
        responseCache.current.invalidate(['messages','conversations'])
        const incoming = update.message
        if (activeConversationTypeRef.current === 'group' && activeConversationIdRef.current === incoming.conversationId)
          window.dispatchEvent(new CustomEvent('chatnet:group-channel-event',{detail:{type:'message',message:incoming}}))
        // SSE messages are live; neither renderer nor Desktop Main compares
        // createdAt against the local clock. Desktop Main plays the alert even
        // in the background, independent of Windows toast delivery.
        if (!isDesktopBuild) {
          const sound = messageSound.current
          sound?.onIncoming(incoming, connectedSession.user.id, messageSoundEnabledRef.current)
          if (import.meta.env.DEV) {
            const diagnostic = sound?.getDiagnostic()
            console.info('[ChatNet incoming sound]', {
              result: diagnostic?.result ?? 'audio-not-initialized',
              audioState: diagnostic?.audioState ?? 'not-initialized',
              enabled: messageSoundEnabledRef.current,
              fromAnotherAccount: incoming.senderId !== connectedSession.user.id,
            })
          }
        }
        notifyDesktopMessage(connectedSession, incoming)
        messageChanges.current.add(incoming.id)
        if (incoming.senderId === connectedSession.user.id && incoming.clientId) {
          handlers.current.onMessageConfirmed(incoming)
          const recovered = loadPendingSend(connectedSession.user.id, sessionId)
          if (recovered?.clientId === incoming.clientId && recovered.conversationId === incoming.conversationId) {
            clearPendingSend(connectedSession.user.id, incoming.clientId)
            if (!incoming.channelId) handlers.current.setMessageDrafts((current) => {
              const existing = current[incoming.conversationId]
              if (!existing || existing.text.trim() !== incoming.text || existing.attachments.length > 0) return current
              const next = { ...current }
              delete next[incoming.conversationId]
              return next
            })
          }
          if (pendingSend.current?.clientId === incoming.clientId) {
            const confirmed = pendingSend.current
            pendingSend.current = null
            // A late SSE receipt also resolves an ambiguous HTTP send. Keep any newer draft.
            handlers.current.setMessageDrafts((current) => {
              if (current[confirmed.conversationId] !== confirmed.draft) return current
              const next = { ...current }
              delete next[confirmed.conversationId]
              return next
            })
          }
          if (messageReceipts.current.has(incoming.clientId)) messageReceipts.current.set(incoming.clientId, incoming)
          handlers.current.setOutgoingMessage((current) => current?.clientId === incoming.clientId ? null : current)
        }
        const currentId = activeConversationIdRef.current

        handlers.current.setConversations((current) => {
          const existing = current.find((item) => item.id === update.conversationId)
          if (!existing) return current
          const incomingTime = Date.parse(incoming.createdAt)
          const previewTime = Date.parse(existing.lastMessageAt || '')
          const advancePreview = Number.isFinite(incomingTime) &&
            (!Number.isFinite(previewTime) || incomingTime > previewTime)
          const next = current.map((item) =>
            item.id === update.conversationId
              ? {
                  ...item,
                  ...(advancePreview ? {
                    lastMessage: incoming.text || attachmentLabel(incoming.attachments),
                    lastMessageSender: incoming.senderDisplayName?.trim() || incoming.sender,
                    lastMessageSenderId: incoming.senderId,
                    lastMessageAt: incoming.createdAt,
                  } : {}),
                  unreadCount:
                    incoming.senderId !== connectedSession.user.id &&
                      (!canMarkConversationRead(currentId, item.id, tabRef.current, document.visibilityState, !isDesktopBuild || document.hasFocus()) ||
                        (activeConversationTypeRef.current === 'group' && activeChannelIdRef.current !== (incoming.channelId || 0)))
                      ? item.unreadCount + 1
                      : item.unreadCount,
                }
              : item,
          )
          return next.sort((a, b) =>
            (b.lastMessageAt || b.createdAt).localeCompare(a.lastMessageAt || a.createdAt),
          )
        })

        void handlers.current.refreshConversations()
        handlers.current.refreshCategoryConversations()

        if ((incoming.channelId || 0) === activeChannelIdRef.current && currentId === update.conversationId) {
          handlers.current.setMessages((current) =>
            current.some((item) => item.id === incoming.id)
              ? current
              : [...current, incoming].sort((a, b) => a.id - b.id),
          )
          if (incoming.senderId !== connectedSession.user.id &&
              canMarkConversationRead(currentId, update.conversationId, tabRef.current, document.visibilityState, !isDesktopBuild || document.hasFocus())) {
            const group = activeConversationTypeRef.current === 'group'
            void handlers.current.apiFetch(group
              ? `/api/conversations/${update.conversationId}/channel-read`
              : `/api/conversations/${update.conversationId}/read`, group
              ? { method: 'POST', headers: { 'Content-Type': 'application/json' },
                  body: JSON.stringify({ channelId: activeChannelIdRef.current }) }
              : { method: 'POST' })
              .then(response => {
                if (isCurrent() && response.ok && group)
                  window.dispatchEvent(new CustomEvent('chatnet:channel-read',{detail:{
                    conversationId:update.conversationId, channelId:incoming.channelId || 0,
                  }}))
              })
              .catch(() => {
                if (isCurrent()) handlers.current.setStatus('Đang kết nối lại...')
              })
          }
        }
      }
    }

    let events: EventSource
    let reconnectTimer: number | undefined
    let lastAppliedId: string | undefined
    let resyncing = false
    let resyncGeneration = 0
    const queued: MessageEvent[] = []
    const remember = (event: MessageEvent) => {
      if (/^\d+-\d+$/.test(event.lastEventId || '')) lastAppliedId = event.lastEventId
    }
    const reconnect = () => {
      if (!isCurrent() || reconnectTimer !== undefined) return
      events.close()
      reconnectTimer = window.setTimeout(() => {
        reconnectTimer = undefined
        if (isCurrent()) connect()
      }, 2000)
    }
    const applyUpdate = (event: MessageEvent) => {
      if (!isCurrent()) return
      if (resyncing) { queued.push(event); return }
      const update = parseRealtimeEvent(event.data)
      if (!update) {
        if (event.lastEventId) { lastAppliedId = '0-0'; reconnect() }
        return
      }
      try {
        handleUpdate(event, update)
        remember(event)
      } catch {
        lastAppliedId = '0-0'
        reconnect()
      }
    }
    const connect = () => {
      const after = lastAppliedId ? `&after=${encodeURIComponent(lastAppliedId)}` : ''
      events = new EventSource(`${API}/api/events?token=${encodeURIComponent(token)}${after}`)
      const source = events
      events.onopen = () => {
        if (!isCurrent() || source !== events) return
        const reconnected = hasOpened || hadConnectionError
        hasOpened = true
        hadConnectionError = false
        lastSSECheckAt = Date.now()
        handlers.current.setStatus('Đang online')
        if (reconnected) window.dispatchEvent(new CustomEvent('chatnet:sse-reconnected', {
          detail: { sessionId },
        }))
        if (!reconnected) {
          lastFriendPollAt = Date.now()
          void handlers.current.refreshFriendConnections()
        }
        refreshMembership(true)
      }
      events.onerror = () => {
        if (!isCurrent() || source !== events) return
        hadConnectionError = true
        if (resyncing) {
          resyncing = false
          queued.length = 0
          lastAppliedId = '0-0'
        }
        handlers.current.setStatus('Đang kết nối lại...')
        // An initial connection can fail before any frame supplies a cursor.
        lastAppliedId ??= '0-0'
        reconnect()
        if (Date.now() - lastSSECheckAt < 30_000) return
        lastSSECheckAt = Date.now()
        if (document.visibilityState === 'visible' && sessionRef.current?.sessionId === sessionId) {
          void handlers.current.checkSession().catch(() => undefined)
        }
      }
      events.addEventListener('session-revoked', () => {
        if (isCurrent() && source === events) handlers.current.expireSession()
      })
      events.addEventListener('update', (event) => {
        if (source === events && reconnectTimer === undefined) applyUpdate(event as MessageEvent)
      })
      events.addEventListener('resync', (event) => {
        if (!isCurrent() || source !== events || reconnectTimer !== undefined) return
        const generation = ++resyncGeneration
        const isCurrentResync = () =>
          isCurrent() && source === events && reconnectTimer === undefined && generation === resyncGeneration
        resyncing = true
        queued.length = 0
        window.dispatchEvent(new CustomEvent('chatnet:sse-reconnected', { detail: { sessionId } }))
        void Promise.all([
          handlers.current.refreshConversations(), handlers.current.refreshFriendConnections(),
          handlers.current.refreshPosts(), handlers.current.refreshStories(),
          handlers.current.reconcileConversationMemberships(),
        ]).then(() => {
          if (!isCurrentResync()) return
          remember(event as MessageEvent)
          resyncing = false
          for (const update of queued.splice(0)) {
            // A malformed or failed frame can start a reconnect. Do not apply
            // later frames from the abandoned source or advance its cursor.
            if (reconnectTimer !== undefined) break
            applyUpdate(update)
          }
        }).catch(() => {
          if (!isCurrentResync()) return
          resyncing = false
          queued.length = 0
          lastAppliedId = '0-0'
          reconnect()
        })
      })
    }
    connect()

    const refreshTimer = window.setInterval(() => {
      if (!isCurrent() || document.visibilityState !== 'visible') return
      void handlers.current.refreshConversations()
      pollFriendsIfStale()
      handlers.current.refreshCategoryConversations()
    }, 20000)
    const membershipTimer = window.setInterval(() => {
      if (!isCurrent()) return
      refreshMembership()
    }, 90000)
    const checkMembership = () => {
      refreshMembership()
    }
    const checkVisibleMembership = () => {
      if (isCurrent() && document.visibilityState === 'visible') {
        checkMembership()
        void handlers.current.refreshConversations()
        handlers.current.refreshCategoryConversations()
        pollFriendsIfStale()
      }
    }
    window.addEventListener('online', checkMembership)
    document.addEventListener('visibilitychange', checkVisibleMembership)
    const syncSequence = membershipSyncSequence
    return () => {
      active = false
      events.close()
      if (reconnectTimer !== undefined) window.clearTimeout(reconnectTimer)
      window.clearInterval(refreshTimer)
      window.clearInterval(membershipTimer)
      window.removeEventListener('online', checkMembership)
      document.removeEventListener('visibilitychange', checkVisibleMembership)
      syncSequence.current += 1
    }
  }, [
    sessionId, token, handlers, sessionRef, activeConversationIdRef, activeChannelIdRef,
    activeConversationTypeRef, membershipEventSequence, membershipSnapshot, membershipSyncSequence,
    messageChanges, messageReceipts, messageSound, messageSoundEnabledRef, pendingSend,
    responseCache, revokedConversationIds, tabRef,
  ])

}
