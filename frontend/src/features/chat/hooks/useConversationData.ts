import { useRef, useState, type Dispatch, type RefObject, type SetStateAction } from 'react'
import { sourceCopyBundle } from '../../../shared/i18n/locale'
import type { AppDataContext } from '../../../shared/types/api'
import { getChatLockStatus } from '../api/chatLock'
import { findConversation, listConversations, listGroupConversations, listMembershipIds, updateConversationReadState } from '../api/conversations'
import { hasConversationMembership } from "../lib/conversationMembershipLifecycle"
import { loadVerifiedMembershipSnapshot } from '../lib/membershipSnapshot'
import { appendConversationPage, loadVerifiedConversationPage } from '../lib/conversationPages'
import { mergeOlderGroups, scanOlderGroupPages } from '../lib/olderGroupPages'
import { CHAT_LIST_PAGE_SIZE, type Conversation, type MessageDraft } from '../types'
type Options = AppDataContext & {
  activeConversationIdRef: RefObject<number | null>
  setMessageDrafts: Dispatch<SetStateAction<Record<number, MessageDraft>>>
  purgeConversation: (id: number, locked?: boolean) => void
}
export function useConversationData({
  session,
  sessionRef,
  apiFetch,
  setStatus,
  setNotice,
  activeConversationIdRef,
  setMessageDrafts,
  purgeConversation,
}: Options) {
  const [conversations, setConversations] = useState<Conversation[]>([])
  const revokedConversationIds = useRef(new Set<number>())
  const membershipSnapshot = useRef<Set<number> | null>(null)
  const membershipSyncSequence = useRef(0)
  const membershipEventSequence = useRef(0)
  const [hasMoreConversations, setHasMoreConversations] = useState(false)
  const [conversationLoadingMore, setConversationLoadingMore] = useState(false)
  const conversationPagingBusy = useRef(false)
  const conversationOffset = useRef(0)
  const refreshSequence = useRef(0)
  const pagingSequence = useRef(0)
  const chatLock = useRef<{ sessionId: string; unlocked: boolean; ids: Set<number> } | null>(null)
  const uncheckedLockIds = useRef(new Set<number>())
  const pagingOwnerSession = useRef<string | null>(null)
  const [conversationListError, setConversationListError] = useState('')
  const lastGroupSync = useRef<{ sessionId: string; membershipRevision: number; at: number } | null>(null)

  // Only dedupe scans with matching session and membership revision.
  const olderGroupScan = useRef<{ sessionId: string; membershipRevision: number; promise: Promise<void> } | null>(null)
  const olderGroupScanSequence = useRef(0)

  // The avatar rail also needs groups beyond the first direct-message page.
  function loadEarlierGroups(sessionId: string): Promise<void> {
    if (sessionRef.current?.sessionId !== sessionId) return Promise.resolve()
    const membershipRevision = membershipEventSequence.current
    if (olderGroupScan.current?.sessionId === sessionId &&
        olderGroupScan.current.membershipRevision === membershipRevision) {
      return olderGroupScan.current.promise
    }
    if (lastGroupSync.current?.sessionId === sessionId &&
        lastGroupSync.current.membershipRevision === membershipRevision &&
        Date.now() - lastGroupSync.current.at < 120_000) return Promise.resolve()

    const sequence = ++olderGroupScanSequence.current
    const isCurrent = () => sessionRef.current?.sessionId === sessionId &&
      olderGroupScanSequence.current === sequence &&
      membershipEventSequence.current === membershipRevision

    const promise = (async () => {
      // Yield once so the new scan lease is installed before the first request.
      await Promise.resolve()
      const completed = await scanOlderGroupPages({
        fetchPage: (limit, offset) => listGroupConversations(apiFetch, limit, offset),
        isCurrent,
        onBatch: groups => {
          if (!isCurrent()) return
          setConversations(current => {
            if (!isCurrent()) return current
            return mergeOlderGroups(current, groups, item =>
              hasConversationMembership(item.id, revokedConversationIds.current, membershipSnapshot.current))
          })
        },
      })
      if (completed && isCurrent()) {
        lastGroupSync.current = { sessionId, membershipRevision, at: Date.now() }
      }
    })()
    const scan = { sessionId, membershipRevision, promise }
    olderGroupScan.current = scan
    void promise.finally(() => {
      if (olderGroupScan.current === scan) olderGroupScan.current = null
    })
    return promise
  }

  async function reconcileConversationMemberships() {
    const sessionId = session?.sessionId;
    if (!sessionId) return;
    const sequence = ++membershipSyncSequence.current;
    const membershipEventAtStart = membershipEventSequence.current;
    const isCurrent = () =>
      sessionRef.current?.sessionId === sessionId &&
      sequence === membershipSyncSequence.current &&
      membershipEventAtStart === membershipEventSequence.current;

    // Never revoke access from incomplete pages, network errors, or stale data.
    const authorized = await loadVerifiedMembershipSnapshot(
      after => listMembershipIds(apiFetch, after),
      isCurrent,
    );
    if (!authorized || !isCurrent()) return;

    membershipSnapshot.current = authorized;
    for (const id of authorized) revokedConversationIds.current.delete(id);
    setConversations(current => current.filter(item => authorized.has(item.id)));
    setMessageDrafts(current => Object.fromEntries(
      Object.entries(current).filter(([id]) => authorized.has(Number(id))),
    ));
    if (activeConversationIdRef.current && !authorized.has(activeConversationIdRef.current)) {
      purgeConversation(activeConversationIdRef.current);
    }
    void refreshConversations();
  }

  /** Hide chats that this session may no longer see. The server names them only while unlocked. */
  async function applyChatLock(sessionId: string, page: Conversation[] | null, isCurrent: () => boolean) {
    const status = await getChatLockStatus(apiFetch).catch(() => null)
    if (!isCurrent()) return null
    const previous = chatLock.current?.sessionId === sessionId ? chatLock.current : null
    if (!status) return previous && !previous.unlocked ? previous.ids : new Set<number>()
    const ids = status.unlocked ? new Set(status.lockedConversationIds) : status.enabled && previous ? previous.ids : new Set<number>()
    const newlyHidden = new Set(previous?.unlocked && !status.unlocked ? ids : [])
    const visible = new Set(page?.map(item => item.id))
    // Another device may have locked a chat that this session never saw as locked.
    if (page) for (const id of uncheckedLockIds.current) {
      if (status.enabled && !status.unlocked && !visible.has(id)) {
        const found = await loadVerifiedConversationPage(() => findConversation(apiFetch, id, AbortSignal.timeout(30_000)), isCurrent)
        if (!isCurrent()) return null
        if (!found) continue
        if (found.length === 0) { ids.add(id); newlyHidden.add(id) }
      }
      uncheckedLockIds.current.delete(id)
    }
    if (previous && previous.unlocked !== status.unlocked) resetConversationPaging()
    chatLock.current = { sessionId, unlocked: status.unlocked, ids }
    if (status.unlocked) return new Set<number>()
    // Keep every id: a cached page can still list a chat that is already locked.
    const hidden = new Set([...ids].filter(id => !visible.has(id)))
    for (const id of hidden) {
      if (newlyHidden.has(id) || activeConversationIdRef.current === id) purgeConversation(id, true)
    }
    return hidden
  }

  async function refreshConversations(changedId?: number) {
    const sessionId = session?.sessionId
    if (!sessionId || sessionRef.current?.sessionId !== sessionId) return
    if (changedId) uncheckedLockIds.current.add(changedId)
    const requestSequence = ++refreshSequence.current
    const isCurrent = () => sessionRef.current?.sessionId === sessionId &&
      refreshSequence.current === requestSequence
    const page = await loadVerifiedConversationPage(
      () => listConversations(apiFetch, CHAT_LIST_PAGE_SIZE),
      isCurrent,
    )
    if (!isCurrent()) return
    const hidden = await applyChatLock(sessionId, page, isCurrent)
    if (!hidden || !isCurrent()) return
    if (!page) {
      setConversationListError('Không tải được danh sách hội thoại từ máy chủ.')
      setStatus('Đang kết nối lại...')
      return
    }
    setConversationListError('')
    setConversations(current => {
      if (!isCurrent()) return current
      const allowed = (item: Conversation) => hasConversationMembership(item.id, revokedConversationIds.current, membershipSnapshot.current)
      const data = page.filter(allowed)
      const freshIds = new Set(data.map(item => item.id))
      return [...data, ...current.filter(item => allowed(item) && !hidden.has(item.id) && !freshIds.has(item.id))]
    })
    conversationOffset.current = Math.max(conversationOffset.current, page.length)
    if (conversationOffset.current === page.length) setHasMoreConversations(page.length === CHAT_LIST_PAGE_SIZE)
    void loadEarlierGroups(sessionId)
  }

  async function setConversationUnread(conversation: Conversation, unread: boolean) {
    const sessionId = session?.sessionId
    if (!sessionId || sessionRef.current?.sessionId !== sessionId) return
    const isCurrent = () => sessionRef.current?.sessionId === sessionId &&
      !revokedConversationIds.current.has(conversation.id)
    try {
      const response = await updateConversationReadState(apiFetch, conversation.id, unread)
      if (!isCurrent()) return
      if (!response.ok) throw new Error(sourceCopyBundle['copy.notifications.system.readFailed'])
      setConversations(current => current.map(item =>
        item.id === conversation.id ? { ...item, manualUnread: unread, unreadCount: unread ? item.unreadCount : 0 } : item))
      void refreshConversations()
    } catch (error) {
      if (isCurrent()) setNotice(error instanceof Error ? error.message : sourceCopyBundle['copy.notifications.system.readFailed'], 'error')
    }
  }

  /** Restart paging when the set of listed conversations changes. */
  function resetConversationPaging() {
    ++pagingSequence.current
    ++olderGroupScanSequence.current
    olderGroupScan.current = null
    lastGroupSync.current = null
    conversationOffset.current = 0
    conversationPagingBusy.current = false
    setConversationLoadingMore(false)
  }

  function removeClearedConversation(id: number) {
    // Invalidate pre-clear pages so an older response cannot restore the row.
    ++refreshSequence.current
    resetConversationPaging()
    setConversations(current => current.filter(item => item.id !== id))
  }

  async function loadMoreConversations() {
    if (!session || sessionRef.current?.sessionId !== session.sessionId || !hasMoreConversations) return
    const sessionId = session.sessionId
    if (conversationPagingBusy.current && pagingOwnerSession.current === sessionId) return
    const requestSequence = ++pagingSequence.current
    pagingOwnerSession.current = sessionId
    const offset = conversationOffset.current
    const isCurrent = () => sessionRef.current?.sessionId === sessionId &&
      pagingSequence.current === requestSequence
    conversationPagingBusy.current = true
    setConversationLoadingMore(true)
    try {
      const data = await loadVerifiedConversationPage(
        () => listConversations(apiFetch, CHAT_LIST_PAGE_SIZE, offset),
        isCurrent,
      )
      if (!isCurrent()) return
      if (!data) {
        setNotice('Không tải thêm được hội thoại. Hãy thử lại.', 'error')
        return
      }
      conversationOffset.current = offset + data.length
      setHasMoreConversations(data.length === CHAT_LIST_PAGE_SIZE)
      setConversations(current => {
        if (!isCurrent()) return current
        return appendConversationPage(current, data, item =>
          hasConversationMembership(item.id, revokedConversationIds.current, membershipSnapshot.current))
      })
    } finally {
      // An earlier session's request must never release a newer page request.
      if (isCurrent()) {
        conversationPagingBusy.current = false
        pagingOwnerSession.current = null
        setConversationLoadingMore(false)
      }
    }
  }


  return {
    conversations,
    setConversations,
    revokedConversationIds,
    membershipSnapshot,
    membershipSyncSequence,
    membershipEventSequence,
    hasMoreConversations,
    setHasMoreConversations,
    conversationLoadingMore,
    conversationListError,
    setConversationLoadingMore,
    conversationPagingBusy,
    conversationOffset,
    reconcileConversationMemberships,
    refreshConversations,
    removeClearedConversation,
    setConversationUnread,
    loadMoreConversations,
  }
}