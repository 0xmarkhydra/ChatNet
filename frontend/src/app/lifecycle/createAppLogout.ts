import type { RefObject } from 'react'
import type { NavigateFunction } from 'react-router-dom'
import type { Session } from '../../shared/types/session'
import type { Notice } from '../../shared/types/api'
import { API } from '../../shared/lib/config'
import { TAB_PATH } from '../router/routes'
import { getOneSignalPushState } from '../../features/notifications/lib/onesignal'

export type AppLogoutDependencies = {
  resetInboxOnLogout: () => void
  resetHistoryOnLogout: () => void
  resetDraftOnLogout: () => void
  resetCollectionsOnLogout: () => void
  resetProfileVisitOnLogout: () => void
  resetProfilePostsOnLogout: () => void
  resetPagingOnLogout: () => void
  setNearbyUsers: (value: never[]) => void
  setNearbyUntil: (value: number) => void
  setNearbyBusy: (value: boolean) => void
  setNearbyScanning: (value: boolean) => void
  closeOutboxForLogout: () => void
  setActiveConversationId: (value: null) => void
  setOutgoingMessage: (value: null) => void
  setPendingPost: (value: null) => void
  setPendingComments: (value: Record<string, never>) => void
  setLikePreviews: (value: Record<string, never>) => void
  setReactionPreviews: (value: Record<string, never>) => void
  setMessageSending: (value: boolean) => void
  setGroupBusy: (value: boolean) => void
  setProfileBusy: (value: null) => void
  setProfileSaving: (value: boolean) => void
  setStoryBusy: (value: boolean) => void
  resetMediaUpload: () => void
  setFriendBusyIds: (value: Set<number>) => void
  setFriendActionBusy: (value: null) => void
  setMessageDrafts: (value: Record<string, never>) => void
  setFriends: (value: never[]) => void
  setFriendRequests: (value: never[]) => void
  setFriendMenuId: (value: null) => void
  setFriendPreview: (value: null) => void
  setFeedComposerOpen: (value: boolean) => void
  setProfileEditorOpen: (value: boolean) => void
  setPostSubmitError: (value: string) => void
  setActiveStoryId: (value: null) => void
  setCommentEditors: (value: Record<string, never>) => void
  setPostAttachments: (value: never[]) => void
  setTranslations: (value: Record<string, never>) => void
  nearbyRequest: { current: number }
  pendingSend: { current: unknown }
  actionLocks: { current: Set<string> }
  pendingRequests: { current: { clear(): void } }
  mutationRequests: { current: { clear(): void } }
  messageReceipts: { current: { clear(): void } }
  messageSound: { current: { clearSeen(): void } | null }
  preferenceRevision: { current: number }
  sendingRef: { current: boolean }
  friendActionRef: { current: { clear(): void } }
  feedRevision: { current: number }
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
    resetInboxOnLogout, resetHistoryOnLogout, resetDraftOnLogout, resetCollectionsOnLogout,
    resetProfileVisitOnLogout, resetProfilePostsOnLogout, resetPagingOnLogout, setNearbyUsers,
    setNearbyUntil, setNearbyBusy, setNearbyScanning, closeOutboxForLogout, setActiveConversationId,
    setOutgoingMessage, setPendingPost, setPendingComments, setLikePreviews, setReactionPreviews,
    setMessageSending, setGroupBusy, setProfileBusy, setProfileSaving, setStoryBusy, resetMediaUpload,
    setFriendBusyIds, setFriendActionBusy, setMessageDrafts, setFriends, setFriendRequests,
    setFriendMenuId, setFriendPreview, setFeedComposerOpen, setProfileEditorOpen, setPostSubmitError,
    setActiveStoryId, setCommentEditors, setPostAttachments, setTranslations, nearbyRequest,
    pendingSend, actionLocks, pendingRequests, mutationRequests, messageReceipts, messageSound,
    preferenceRevision, sendingRef, friendActionRef, feedRevision, visitorUsername, navigate,
    sessionRef, endSession, setNotice,
  } = deps

  // Best-effort remote unsubscription must never block local logout.
  function unsubscribeRemotePresence(currentToken?: string) {
    if (currentToken) {
      void fetch(`${API}/api/users/nearby`, {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${currentToken}` },
        keepalive: true,
      }).catch(() => undefined)
    }
    void getOneSignalPushState()
      .then(async state => {
        if (!currentToken || !state.subscriptionId) return
        await fetch(`${API}/api/push/subscription`, {
          method: 'DELETE',
          headers: {
            Authorization: `Bearer ${currentToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ subscriptionId: state.subscriptionId }),
        })
      })
      .catch(() => undefined)
  }

  // Never end a session while its optimistic outbox still appears sendable.
  function clearOutgoingBeforeSessionEnd() {
    closeOutboxForLogout()
    pendingSend.current = null
  }

  function resetFeatureStateAfterSessionEnd() {
    resetInboxOnLogout()
    setActiveConversationId(null)
    resetHistoryOnLogout()
    setOutgoingMessage(null)
    setPendingPost(null)
    setPendingComments({})
    setLikePreviews({})
    setReactionPreviews({})
    actionLocks.current = new Set<string>()
    pendingRequests.current.clear()
    mutationRequests.current.clear()
    messageReceipts.current.clear()
    messageSound.current?.clearSeen()
    ++preferenceRevision.current
    sendingRef.current = false
    setMessageSending(false)
    setGroupBusy(false)
    setProfileBusy(null)
    setProfileSaving(false)
    setStoryBusy(false)
    resetMediaUpload()
    friendActionRef.current.clear()
    setFriendBusyIds(new Set())
    setFriendActionBusy(null)
    ++feedRevision.current
    setMessageDrafts({})
    setFriends([])
    setFriendRequests([])
    setFriendMenuId(null)
    setFriendPreview(null)
    resetDraftOnLogout()
    resetCollectionsOnLogout()
    resetProfileVisitOnLogout()
    setFeedComposerOpen(false)
    setProfileEditorOpen(false)
    setPostSubmitError('')
    resetProfilePostsOnLogout()
    resetPagingOnLogout()
    setActiveStoryId(null)
    setCommentEditors({})
    setPostAttachments([])
    setTranslations({})
  }

  function logout(revoke = true, clearStorage = true) {
    if (visitorUsername) navigate(TAB_PATH.chat, { replace: true })
    const currentToken = sessionRef.current?.token
    ++nearbyRequest.current
    setNearbyUsers([])
    setNearbyUntil(0)
    setNearbyBusy(false)
    setNearbyScanning(false)
    unsubscribeRemotePresence(currentToken)
    clearOutgoingBeforeSessionEnd()
    endSession(revoke, clearStorage, setNotice)
    resetFeatureStateAfterSessionEnd()
  }
  return logout
}