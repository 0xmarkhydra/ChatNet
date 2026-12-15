import type { RefObject } from 'react'
import type { NavigateFunction } from 'react-router-dom'
import type { Session } from '../../shared/types/session'
import type { Notice } from '../../shared/types/api'
import { API } from '../../shared/lib/config'
import { TAB_PATH } from '../router/routes'
import { getOneSignalPushState } from '../../features/notifications/lib/onesignal'
import { syncPushSubscription } from '../../features/notifications/api/push'
import { stopNearbyPresence } from '../../features/discover/api/explore'
import { resetProfileVisitOnLogout, resetProfilePostsOnLogout } from '../../features/profile/utils/profileLogoutReset'

export type AppLogoutDependencies = {
  chatInbox: {
    resetInboxOnLogout: () => void
  }
  chatRoom: {
    resetHistoryOnLogout: () => void
    setGroupBusy: (value: boolean) => void
  }
  chatPanel: {
    setActiveConversationId: (value: null) => void
  }
  chatRuntime: {
    setOutgoingMessage: (value: null) => void
    setReactionPreviews: (value: Record<string, never>) => void
    setMessageSending: (value: boolean) => void
    pendingSend: { current: unknown }
    messageReceipts: { current: { clear(): void } }
    sendingRef: { current: boolean }
  }
  chatDrafts: {
    setMessageDrafts: (value: Record<string, never>) => void
  }
  chatOutbox: {
    closeOutboxForLogout: () => void
  }
  feedData: {
    resetCollectionsOnLogout: () => void
    resetPagingOnLogout: () => void
    feedRevision: { current: number }
  }
  feedUi: {
    setPendingPost: (value: null) => void
    setPendingComments: (value: Record<string, never>) => void
    setLikePreviews: (value: Record<string, never>) => void
    setStoryBusy: (value: boolean) => void
    setFeedComposerOpen: (value: boolean) => void
    setActiveStoryId: (value: null) => void
    setCommentEditors: (value: Record<string, never>) => void
  }
  feedMutations: {
    resetDraftOnLogout: () => void
    setPostSubmitError: (value: string) => void
    setPostAttachments: (value: never[]) => void
  }
  profile: {
    setProfileBusy: (value: null) => void
    setProfileSaving: (value: boolean) => void
    setProfileEditorOpen: (value: boolean) => void
  } & Parameters<typeof resetProfileVisitOnLogout>[0] & Parameters<typeof resetProfilePostsOnLogout>[0]
  nearby: {
    setNearbyUsers: (value: never[]) => void
    setNearbyUntil: (value: number) => void
    setNearbyBusy: (value: boolean) => void
    setNearbyScanning: (value: boolean) => void
    nearbyRequest: { current: number }
  }
  contacts: {
    setFriends: (value: never[]) => void
    setFriendRequests: (value: never[]) => void
  }
  friendSearch: {
    setFriendBusyIds: (value: Set<number>) => void
    setFriendActionBusy: (value: null) => void
    setFriendMenuId: (value: null) => void
    friendActionRef: { current: { clear(): void } }
  }
  translation: {
    setTranslations: (value: Record<string, never>) => void
  }
  locale: {
    preferenceRevision: { current: number }
  }
  resetMediaUpload: () => void
  setFriendPreview: (value: null) => void
  actionLocks: { current: Set<string> }
  pendingRequests: { current: { clear(): void } }
  mutationRequests: { current: { clear(): void } }
  messageSound: { current: { clearSeen(): void } | null }
  visitorUsername: string | null
  navigate: NavigateFunction
  sessionRef: RefObject<Session | null>
  endSession: (revoke?: boolean, clearStorage?: boolean, notify?: Notice) => void
  setNotice: Notice
}

/**
 * Performs the original ordered logout teardown. Clearing chat outbox state
 * before ending the session is intentional: do not allow late retries to leak
 * across identities. The remaining feature resets run in their original order.
 */
export function createAppLogout(deps: AppLogoutDependencies) {
  const {
    chatInbox, chatRoom, chatPanel, chatRuntime, chatDrafts, chatOutbox,
    feedData, feedUi, feedMutations, profile, nearby, contacts, friendSearch, translation, locale,
    resetMediaUpload, setFriendPreview, actionLocks, pendingRequests, mutationRequests,
    messageSound, visitorUsername, navigate, sessionRef, endSession, setNotice,
  } = deps

  // Best-effort remote unsubscription must never block local logout.
  function unsubscribeRemotePresence(currentToken?: string) {
    if (!currentToken) return
    // Capture the retiring token: the session-aware client may already belong to a new account.
    const request = (path: string, init?: RequestInit) => fetch(`${API}${path}`, {
      ...init,
      headers: { Authorization: `Bearer ${currentToken}`, ...init?.headers },
    })
    void stopNearbyPresence(request, { keepalive: true }).catch(() => undefined)
    void getOneSignalPushState()
      .then(async state => {
        if (state.subscriptionId) await syncPushSubscription(request, state.subscriptionId, false)
      })
      .catch(() => undefined)
  }

  // Never end a session while its optimistic outbox still appears sendable.
  function clearOutgoingBeforeSessionEnd() {
    chatOutbox.closeOutboxForLogout()
    chatRuntime.pendingSend.current = null
  }

  function resetFeatureStateAfterSessionEnd() {
    chatInbox.resetInboxOnLogout()
    chatPanel.setActiveConversationId(null)
    chatRoom.resetHistoryOnLogout()
    chatRuntime.setOutgoingMessage(null)
    feedUi.setPendingPost(null)
    feedUi.setPendingComments({})
    feedUi.setLikePreviews({})
    chatRuntime.setReactionPreviews({})
    actionLocks.current = new Set<string>()
    pendingRequests.current.clear()
    mutationRequests.current.clear()
    chatRuntime.messageReceipts.current.clear()
    messageSound.current?.clearSeen()
    ++locale.preferenceRevision.current
    chatRuntime.sendingRef.current = false
    chatRuntime.setMessageSending(false)
    chatRoom.setGroupBusy(false)
    profile.setProfileBusy(null)
    profile.setProfileSaving(false)
    feedUi.setStoryBusy(false)
    resetMediaUpload()
    friendSearch.friendActionRef.current.clear()
    friendSearch.setFriendBusyIds(new Set())
    friendSearch.setFriendActionBusy(null)
    ++feedData.feedRevision.current
    chatDrafts.setMessageDrafts({})
    contacts.setFriends([])
    contacts.setFriendRequests([])
    friendSearch.setFriendMenuId(null)
    setFriendPreview(null)
    feedMutations.resetDraftOnLogout()
    feedData.resetCollectionsOnLogout()
    resetProfileVisitOnLogout(profile)
    feedUi.setFeedComposerOpen(false)
    profile.setProfileEditorOpen(false)
    feedMutations.setPostSubmitError('')
    resetProfilePostsOnLogout(profile)
    feedData.resetPagingOnLogout()
    feedUi.setActiveStoryId(null)
    feedUi.setCommentEditors({})
    feedMutations.setPostAttachments([])
    translation.setTranslations({})
  }

  function logout(revoke = true, clearStorage = true) {
    if (visitorUsername) navigate(TAB_PATH.chat, { replace: true })
    const currentToken = sessionRef.current?.token
    ++nearby.nearbyRequest.current
    nearby.setNearbyUsers([])
    nearby.setNearbyUntil(0)
    nearby.setNearbyBusy(false)
    nearby.setNearbyScanning(false)
    unsubscribeRemotePresence(currentToken)
    clearOutgoingBeforeSessionEnd()
    endSession(revoke, clearStorage, setNotice)
    resetFeatureStateAfterSessionEnd()
  }
  return logout
}