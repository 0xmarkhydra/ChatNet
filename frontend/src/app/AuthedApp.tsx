import { createFeedSectionBindings } from "../features/feed/components/createFeedSectionBindings";
import { createProfileSectionBindings, createProfileOverviewSectionBindings } from "../features/profile/components/createProfileSectionBindings";
import { createChatSectionBindings } from "../features/chat/components/createChatSectionBindings";
import { resetProfileVisitOnLogout, resetProfilePostsOnLogout } from "../features/profile/utils/profileLogoutReset";
import { UiLocaleContext } from "../shared/i18n/locale";
import ConversationCategories from "../features/chat/components/ConversationCategories";
import { SessionResponseCache } from "../shared/lib/sessionCache";
import VisitorProfile from "../features/profile/components/VisitorProfile";
import { userLabel } from "../shared/utils/userLabel";
import { useChatMessageRuntime } from "../features/chat/hooks/useChatMessageRuntime";
import { useActiveChatPresentation } from "../features/chat/hooks/useActiveChatPresentation";
import "../features/chat/styles/chat-pins.css";
import { useSession } from "../shared/context/SessionContext";
import { useApi } from "../shared/context/ApiContext";
import { useNotice } from "../shared/context/NoticeContext";
import { useAppRealtime } from "./hooks/useAppRealtime";
import { createAppLogout } from "./lifecycle/createAppLogout";
import { createAppTabSwitch } from "./navigation/createAppTabSwitch";
import { useFeedRouteLifecycle } from "./navigation/useFeedRouteLifecycle";
import { useFeedPostSurface } from "../features/feed/hooks/useFeedPostSurface";
import { useAppChatSearchState } from "./hooks/useAppChatSearchState";
import { useFeedRefreshInterval } from "./hooks/useFeedRefreshInterval";
import { useAppInstallState } from "./hooks/useAppInstallState";
import { useLatest } from "../shared/hooks/useLatest";
import { useSessionKeepalive } from "./hooks/useSessionKeepalive";
import { useChatOutboxReconnect } from "./hooks/useChatOutboxReconnect";
import { useUnreadDocumentTitle } from "./hooks/useUnreadDocumentTitle";
import { useDesktopShortcuts } from "./hooks/useDesktopShortcuts";
import { useDesktopNotifications } from "../features/chat/hooks/useDesktopNotifications";
import { useChatInboxRuntime } from "../features/chat/hooks/useChatInboxRuntime";
import { revokeConversationMembership,restoreConversationFromNotification } from "../features/chat/lib/conversationMembershipLifecycle";
import { useChatRoomRuntime } from "../features/chat/hooks/useChatRoomRuntime";
import { useContactData,useContactSurfaceLifecycle } from "../features/contacts/hooks/useContactData";
import { selectFriendRelationship } from "../features/contacts/utils/friendRelationship";
import { useFeedDataRuntime } from "../features/feed/hooks/useFeedDataRuntime";

import { API } from "../shared/lib/config";
import type { Post } from "../features/feed/types";
import { selectPendingStoryView } from "../features/feed/utils/selectPendingStoryView";
import { createOpenOwnStory } from "../features/feed/utils/createOpenOwnStory";
import type { Tab } from "../shared/types/navigation";
import { useLocation,useNavigate } from "react-router-dom";
import { ROUTE,TAB_PATH,chatConversationIdFromPath,feedPostIdFromPath,feedPostPath } from "./router/routes";
import { useAppRouteNavigation } from "./router/useAppRouteNavigation";
import { useStoryCreationRoute } from "../features/feed/hooks/useStoryCreationRoute";
import { useGlobalSearchShortcut } from "./navigation/useGlobalSearchShortcut";
import { resolveDesktopSection } from "./navigation/resolveDesktopSection";
import { createVisitorNavigation } from "./navigation/createVisitorNavigation";
import { useMessageSoundPreference } from "./hooks/useMessageSoundPreference";
import { useChatConversationRoute } from "./router/useChatConversationRoute";
import { useChatRouteConversation } from "../features/chat/hooks/useChatRouteConversation";
import type { InstallPromptEvent } from "../features/pwa/types";
import {
type ToastKind,
} from "../shared/utils/toast";
import CommunitySuggestions from "../features/discover/components/CommunitySuggestions";
import { createPostComposerPresenter as PostComposerPresenter } from "../features/feed/components/createPostComposerPresenter";
import ReactionParticipantsDialog from "../shared/ui/ReactionParticipantsDialog";
import { useGroupActivities } from "../features/chat/components/GroupActivities";
import ProfileIdentityForm from "../features/profile/components/ProfileIdentityForm";
import BottomNavigation from "./navigation/BottomNavigation";
import AppSidebar from "./navigation/AppSidebar";
import { useDesktopScreenshot } from "./navigation/useDesktopScreenshot";
import { useNotificationPresentation } from "../features/notifications/hooks/useNotificationPresentation";
import "../features/chat/styles/community-groups.css";
import GroupInviteJoinDialog from "../features/chat/components/GroupInviteJoinDialog";
import ContactsView from "../features/contacts/components/ContactsView";
import PrivacyControls from "../features/profile/components/PrivacyControls";
import {
type Dispatch,
type MutableRefObject,
type SetStateAction,
useCallback,
useMemo,
useRef,
useState
} from "react";
import { createFeedSurfacePresentation } from "../features/feed/components/createFeedSurfacePresentation";

import {
createSessionClient,
type Session,
} from "../features/auth/lib/session";

import { resolveEffectiveLocale } from "../features/i18n/lib/i18n";
import { useLanguagePresentation } from "../features/i18n/hooks/useLanguagePresentation";
import { isAppLocale } from "../shared/i18n/supportedLocales";
import { useDocumentLocale } from "../features/i18n/hooks/useDocumentLocale";

import AppShellHeader from "./header/AppShellHeader";
import AppLayout from "./layouts/AppLayout";
import AppShellOverlays from "./layouts/AppShellOverlays";
import { mergeContactSearchResults } from "./selectors/appListSelectors";
import { withContactNicknames, selectConversationRail } from "../features/chat/lib/conversationRailSelectors";
import { selectDisplayedFeedPosts } from "./selectors/feedListSelector";
import { createSecondaryPageSlots } from "./router/createSecondaryPageSlots";
import AppShellNotices from "./layouts/AppShellNotices";
import AppShellCallManager from "./layouts/AppShellCallManager";

import { useAuthedDeepLinks } from "./navigation/useAuthedDeepLinks";
import AppQuickSearch from "./header/AppQuickSearch";
import CallsSection from "../features/calls/components/CallsSection";
import ChatTranslationSection from "../features/chat/components/ChatTranslationSection";
import FeedPostDetail from "../features/feed/components/FeedPostDetail";
import FeedSection from "../features/feed/components/FeedSection";
import { useConversationNotificationToggle } from "../features/chat/hooks/useConversationNotificationToggle";
import StoryRouteStatus from "../features/feed/components/StoryRouteStatus";
import StoryOverlay from "../features/feed/components/StoryOverlay";
import { useStoryViewerSurface } from "../features/feed/hooks/useStoryViewerSurface";
import ProfileOverviewSection from "../features/profile/components/ProfileOverviewSection";
import ProfileSection from "../features/profile/components/ProfileSection";
import type { MobileProfileSettingsView } from "../features/profile/components/MobileProfileSettings";
import ChatSection from "../features/chat/components/ChatSection";
import ChatActionDialogs from "../features/chat/components/ChatActionDialogs";
import ChatShareDialogs from "../features/chat/components/ChatShareDialogs";
import { useMobileHeaderSearch } from "./header/useMobileHeaderSearch";
import StoryDraftOverlay from "../features/feed/components/StoryDraftOverlay";
import AppComposerOverlays from "./layouts/AppComposerOverlays";
import { useNearbyDiscovery } from "../features/discover/hooks/useNearbyDiscovery";
import { useAccountSessions } from "../features/auth/hooks/useAccountSessions";
import { usePushController } from "../features/notifications/hooks/usePushController";
import { useMessageClipboard } from "../features/chat/hooks/useMessageClipboard";
import { useMediaUploadController,useMediaUploads } from "../features/chat/hooks/useMediaUploads";
import { useContactActions } from "../features/contacts/hooks/useContactActions";
import { useTranslationActions } from "../features/chat/hooks/useTranslationActions";
import { useChatMutationRuntime } from "../features/chat/hooks/useChatMutationRuntime";
import { useConversationHistory } from "../features/chat/hooks/useConversationHistory";
import { useGroupChannels } from "../features/chat/hooks/useGroupChannels";
import { useGroupChannelLiveSync } from "../features/chat/hooks/useGroupChannelLiveSync";
import { useDirectConversations } from "../features/chat/hooks/useDirectConversations";
import { useGroupCreation } from "../features/chat/hooks/useGroupCreation";
import { usePostMentions } from "../features/feed/hooks/usePostMentions";
import { createOpenMentionPost } from "../features/feed/utils/createOpenMentionPost";
import { useFeedMutationRuntime } from "../features/feed/hooks/useFeedMutationRuntime";
import PostMediaViewer from "../features/feed/components/PostMediaViewer";
import { useInviteSharing } from "../features/profile/hooks/useInviteSharing";
import { useStoryActions } from "../features/feed/hooks/useStoryActions";
import { usePrivacySettings } from "../features/settings/hooks/usePrivacySettings";
import { useNearbyState } from "../features/discover/hooks/useNearbyState";
import { useBlockedUsers } from "../features/contacts/hooks/useBlockedUsers";
import { useFriendSearch } from "../features/contacts/hooks/useFriendSearch";
import { useFriendSearchRequests } from "../features/contacts/hooks/useFriendSearchRequests";
import { useAppLocaleState } from "../features/i18n/hooks/useAppLocaleState";
import { useLanguagePreferencesLifecycle } from "../features/i18n/hooks/useLanguagePreferencesLifecycle";
import { useTranslationState } from "../features/chat/hooks/useTranslationState";
import { useProfileState,useProfileSurfaceLifecycle } from "../features/profile/hooks/useProfileState";
import { createProfileEditorPresentation } from "../features/profile/hooks/createProfileEditorPresentation";
import { useProfileIdentityActions } from "../features/profile/hooks/useProfileIdentityActions";
import { useFeedUiState } from "../features/feed/hooks/useFeedUiState";
import { useChatPanelState } from "../features/chat/hooks/useChatPanelState";
import { useScopedState } from "../shared/hooks/useScopedState";
import { useGroupWorkspaceState } from "../features/chat/hooks/useGroupWorkspaceState";
import { useChatDraftState } from "../features/chat/hooks/useChatDraftState";
import { useConversationViewReset } from "../features/chat/hooks/useConversationViewReset";
import { useIncomingMessageAutoTranslation } from "../features/chat/hooks/useIncomingMessageAutoTranslation";
import { useChatOutboxState } from "../features/chat/hooks/useChatOutboxState";
import { useChatOutboxReceiptReconciliation } from "../features/chat/hooks/useChatOutboxReceiptReconciliation";
import { useChatQuickSelectionActions } from "../features/chat/hooks/useChatQuickSelectionActions";
import { useChatComposerSurface } from "../features/chat/hooks/useChatComposerSurface";
import { useSessionsPanel } from "../features/auth/hooks/useSessionsPanel";

export type AuthedAppProps = {
  responseCache: MutableRefObject<SessionResponseCache>;
  sessionClient: ReturnType<typeof createSessionClient>;
  saveSession: (next: Session) => void;
  endSession: (
    revoke?: boolean,
    clearStorage?: boolean,
    notify?: (message: string, kind?: ToastKind) => void,
  ) => void;
  installPrompt: InstallPromptEvent | null;
  setInstallPrompt: Dispatch<SetStateAction<InstallPromptEvent | null>>;
};

export default function AuthedApp({
  responseCache,
  sessionClient,
  saveSession,
  endSession,
  installPrompt,
  setInstallPrompt,
}: AuthedAppProps) {
  const { session, sessionRef } = useSession();
  const { apiFetch, prefetchChat, pendingRequests, mutationRequests } = useApi();
  const { notice, setNotice, dismissNotice } = useNotice();
  const screenshot = useDesktopScreenshot(setNotice);
  const { chatCreateError, directUsername, groupCreateStep, groupWorkspaceMode, newChatMode, quickCreateOpen, setChatCreateError, setDirectUsername, setGroupCreateStep, setGroupWorkspaceMode, setNewChatMode, setQuickCreateOpen } = useGroupWorkspaceState({  });

  const profileState = useProfileState({ sessionId: session?.sessionId ?? null });
  const {
    isProfileDesktop, profileBioDraft, profileBusy, profileCityDraft, profilePublicDetailsDraft, profileComposerOpen,
    profileDisplayNameDraft, profileEditorOpen, profileIdentityRef, profileMedia, profilePosts, profileSaving,
    profileTimelineOpen, profileUsernameDraft, setProfileBioDraft, setProfileBusy, setProfileCityDraft,
    setProfilePublicDetailsDraft, setProfileComposerOpen, setProfileDisplayNameDraft, setProfileEditorOpen,
    setProfileMedia, setProfileSaving, setProfileTimelineOpen, setProfileUsernameDraft,
  } = profileState;

  const localeState = useAppLocaleState({  });
  const {
    appLocale, languageSearch, localeSearch, setAppLocale, setLanguageSearch, setLocalePickerOpen, setLocaleSearch,
    setTranslationPickerOpen, uiBundle,
  } = localeState;

  const { friendActionBusy, friendActionRef, friendBusyIds, friendMenuId, friendQuery, friendResults, friendSearchError, friendSearchRetry, friendSearching, setFriendActionBusy, setFriendBusyIds, setFriendMenuId, setFriendQuery, setFriendResults, setFriendSearchError, setFriendSearchRetry, setFriendSearching } = useFriendSearch({  });

  const blockedState = useBlockedUsers({ sessionId: session.sessionId });
  const {
    blockedBusy, setBlockedBusy, setBlockedError, setBlockedOpen, setBlockedUsers,
  } = blockedState;

  const { nearbyBusy, nearbyRadiusKm, nearbyRequest, nearbyResultRadiusKm, nearbyScanning, nearbyUntil, nearbyUsers, setNearbyBusy, setNearbyRadiusKm, setNearbyResultRadiusKm, setNearbyScanning, setNearbyUntil, setNearbyUsers } = useNearbyState({  });

  const sessionsState = useSessionsPanel({ session });
  const {
    managedSessions, sessionsBusy, setManagedSessions, setSessionsBusy, setSessionsError, setSessionsOpen,
  } = sessionsState;



  const routeLocation = useLocation();
  const isSearchResultsRoute = routeLocation.pathname === "/search";
  const navigate = useNavigate();
  useGlobalSearchShortcut();
  const {
    tab, setTab, contactsScreen, setContactsScreen,
    desktopProfileSettings, setDesktopProfileSettings,
    visitorUsername, openVisitorProfile, closeVisitor,
  } = useAppRouteNavigation();
  const feedUi = useFeedUiState({ tab, sessionId: session.sessionId });
  const {
    likePreviews, pendingComments, pendingPost, setLikePreviews, setPendingComments, setPendingPost, activePostId,
    activeStoryId, isStoryReply, openStoryReply, commentEditors, commentSortOrder, feedCheckInLocation,
    feedCheckInOpen, feedCommunitiesOpen, feedComposerOpen, feedFilter, feedViewRef, searchHasScrolled,
    setActivePostId, setActiveStoryId, setCommentEditors, setCommentSortOrder, setFeedCheckInLocation,
    setFeedCheckInOpen, setFeedCommunitiesOpen, setFeedComposerOpen, setFeedFilter, setSearchHasScrolled,
    setStoryBusy, setStoryDraft: setStoryDraftState, storyBusy, storyDraft: storedStoryDraft, postComposerRef,
    feedAlbumInputRef,
  } = feedUi;

  const { storyDraft, setStoryDraft } = useStoryCreationRoute(storedStoryDraft, setStoryDraftState);

  const tabRef = useLatest(tab);
  const {
    globalSearch, setGlobalSearch, chatListQuery: desktopChatListQuery, setChatListQuery: setDesktopChatListQuery,
    chatListFilter, setChatListFilter,
    quickSearchOpen, setQuickSearchOpen, phoneSearchLayout, quickSearchAnchorRef,
    chatSearchJump, setChatSearchJump,
    nextChatSearchJumpRevision, lastScrolledSearchJump,
  } = useAppChatSearchState();
  const chatPanel = useChatPanelState({ sessionId: session.sessionId, chatVisible: tab === 'chat' });
  const {
    activeConversationId, setActiveConversationId, activeConversationIdRef, selectedChannelId, activeChannelIdRef,
    groupChannels, shareTarget, openPostShare, openMessageForward, dismissShareTarget, conversationActionId,
    conversationMenuPosition, groupActivityCreateKind, groupActivityViewedId, groupChannelBusy, historyActionBusy,
    messageActionId, messageActionMode, replyingTo, setChannelSelection, setConversationActionId,
    setConversationDetailsOpen, setGroupActivityCreateKind, setGroupActivityViewedId, setGroupChannelBusy,
    setGroupChannelState, setGroupMemberViewOpen, setHistoryActionBusy, setMessageActionId, setMessageSearchOpen,
    setReplyingTo, setSharedContentOpen,
  } = chatPanel;
  const selectRoutedConversation = useChatConversationRoute(activeConversationId, setActiveConversationId);
  const chatRuntime = useChatMessageRuntime();
  const {
    messagesScrollRef, messageScrollAtBottom, ownSendScrollConversation, messageCopyTarget, messageSending,
    setMessageSending, sendingRef, setOutgoingMessage, reactionPreviews, setReactionPreviews, messageChanges,
    resetMessageChanges, messageReceipts, pendingSend,
  } = chatRuntime;

  const chatDrafts = useChatDraftState({
    userId: session?.user.id ?? 0,
    sessionRef,
    activeConversationId,
    selectedChannelId,
  });
  const {
    setMessageDrafts, setChannelDrafts, channelDraftKey, draft, messageText, messageAttachments,
  } = chatDrafts;
  const [reactionTarget, setReactionTarget] = useScopedState<{
    kind: "message" | "post"; id: number; initialEmoji?: string;
    portalContainer?: HTMLElement;
    reactions?: { emoji: string; count: number }[];
  } | null>(session?.sessionId ?? null, null);
  // Cross-feature locks are intentionally shared by Chat, Feed and other mutations.
  const actionLocks = useRef(new Set<string>());
  const chatOutboxState = useChatOutboxState({ session, sessionRef, actionLocksRef: actionLocks, setNotice });
  const {
    confirmOutgoingMessage, closeOutboxForLogout, chatOutboxRef, chatOutboxSession, sendingClientIDs,
    retryOutboxBusy, setChatOnline, updateChatOutbox,
  } = chatOutboxState;
  const preferenceRevision = useRef(0);
  const advancePreferenceRevision = useCallback(() => ++preferenceRevision.current, []);
  const { openVisitor, setFriendPreview } = createVisitorNavigation({
    getOwnUsername: () => session?.user.username,
    openOwnProfile: () => {
      setTab("profile");
      setProfileTimelineOpen(true);
    },
    openVisitorProfile,
    closeVisitor,
    visitorUsername,
  });
  const [qrOpen, setQrOpen] = useState<"mine" | "scan" | null>(null);
  const [desktopSectionState, setDesktopSection] = useState<
    "groups" | "calls" | null
  >(null);
  const desktopSection = resolveDesktopSection(routeLocation.pathname, desktopSectionState);
  const translationSettingsScope = JSON.stringify([session.user.id, activeConversationId]);
  const [translationSettingsConversationId, setTranslationSettingsConversationId] = useScopedState<number | null>(translationSettingsScope, null);
  const desktopProfileOverview = isProfileDesktop && !desktopProfileSettings;
  const mobileSettingsScope = tab === "profile" && profileTimelineOpen && !isProfileDesktop ? session?.sessionId ?? null : null;
  const [mobileSettingsView, setMobileSettingsView] = useScopedState<MobileProfileSettingsView>(mobileSettingsScope, null);
  const { mobileChatSurface, setMobileChatSurface, mobileQuery, setMobileQuery, mobileHeaderSearch, mobileChannelQuery, setMobileChannelQuery, mobileChatHeaderActionsRef, registerMobileChatHeaderActions, chatListQuery, setChatListQuery, feedQuery } = useMobileHeaderSearch({
    sessionId: session?.sessionId ?? null, routeLocation, tab, phoneSearchLayout, desktopSection,
    activeConversationId, selectedChannelId, feedFilter, feedCommunitiesOpen, chatListFilter, profileTimelineOpen,
    mobileSettingsView, translationSettingsConversationId, desktopChatListQuery, setDesktopChatListQuery, activePostId, globalSearch,
  });
  useProfileSurfaceLifecycle(tab === "profile" && (profileTimelineOpen || desktopProfileOverview), setProfileComposerOpen, setProfileEditorOpen);
  const { mentions: postMentions, readPostMention, manageNotification, isCurrentVisit: isCurrentMentionVisit } = usePostMentions({
    sessionId: session?.sessionId ?? null,
    notificationsTab: tab === "notifications",
    apiFetch,
    onReadError: message => setNotice(message, "error"),
  });
  const rememberFeedScroll = useFeedRouteLifecycle({
    tab,
    sessionId: session.sessionId,
    feedFilter,
    searchKey: feedQuery.trim().toLocaleLowerCase('vi-VN'),
    feedViewRef,
    setSearchHasScrolled,
    pathname: routeLocation.pathname,
    search: routeLocation.search,
    historyKey: routeLocation.key,
    getPostIdFromPath: feedPostIdFromPath,
    setActivePostId,
  });
  const { mediaUploading, mediaUploadProgress, mediaUploadAbort, uploadMediaFiles, resetMediaUpload } = useMediaUploadController({ apiFetch, session, sessionRef });
  const [translationSettingsSearch, setTranslationSettingsSearch] =
    useState("");
  const translationState = useTranslationState({ session, activeConversationId });
  const {
    activeChatTranslationSettings, effectiveAutoTranslate, effectiveTargetLanguage, autoTranslate,
    conversationTranslationOverrides, manuallyTranslated, setAutoTranslate, setConversationTranslationOverrides,
    setManuallyTranslated, setTargetLanguage, setTranslationFailures, setTranslationMenuOpen,
    setTranslationOriginals, setTranslationPending, setTranslations, targetLanguage, translationAttempted,
    translationFailures, translationLanguageRef, translationMenuOpen, translationOriginals, translationPending,
    translations,
  } = translationState;
  const [translationPreferencesLoaded, setTranslationPreferencesLoaded] =
    useState(false);
  const [status, setStatus] = useState("Đang kết nối...");
  const isStandalone = useAppInstallState(() => {
    setInstallPrompt(null);
    setNotice("Sovo đã được cài vào thiết bị");
  });
  const { messageSoundEnabled, setMessageSoundEnabled, messageSoundEnabledRef, messageSound } = useMessageSoundPreference();
  const { messageInputRef } = useChatComposerSurface({ tab, activeConversationId, desktopSection, messageText });

  useDesktopShortcuts({
    sessionRef,
    onOpenChat: () => setTab("chat"),
    messageInputRef,
  });

  const privacyState = usePrivacySettings({ apiFetch, session, setNotice, locale: resolveEffectiveLocale(appLocale, isAppLocale), bundle: uiBundle });
  const {
    privacy, privacyBusy, privacyError, privacyLoading, changePrivacy, setPrivacyRetry,
  } = privacyState;


  const chatInbox = useChatInboxRuntime({
    session, sessionRef, apiFetch, setStatus, setNotice,
    activeConversationIdRef, setMessageDrafts, purgeConversation,
  });
  const {
    conversations, setConversations, revokedConversationIds, membershipSnapshot, membershipSyncSequence,
    membershipEventSequence, hasMoreConversations, conversationLoadingMore, reconcileConversationMemberships,
    refreshConversations, removeClearedConversation, setConversationUnread, loadMoreConversations,
    conversationCategories, resetInboxOnLogout,
  } = chatInbox;

  const {
    friends,
    setFriends,
    friendRequests,
    setFriendRequests,
    contactMetadata,
    setContactMetadata,
    friendSyncRequest: friendSyncRequestRef,
    friendSyncSessionId,
    friendSyncError,
    friendSyncBusy,
    clearFriendConnections,
    refreshFriendConnections,
  } = useContactData({
    session,
    sessionRef,
    apiFetch,
    setStatus,
    setNotice,
  });

  const feedData = useFeedDataRuntime({
    session, sessionRef, apiFetch, setStatus, setNotice, actionLocks, setActivePostId,
    tab, routeLocation, feedQuery, feedFilter, searchHasScrolled, setTab,
  });
  const {
    feedRevision, posts, setPosts, savedPosts, stories, storyLoadState, setStories, refreshPosts,
    syncFeedPost: syncFeedDataPost, removeFeedPost: removeFeedDataPost, refreshStories, detailCommentId, routedPost,
    followingFeed, feedSearchActive, postSearch,
  } = feedData;

  const chatRoom = useChatRoomRuntime({
    session, sessionRef, apiFetch, setNotice, activeConversationId, activeChannelId: selectedChannelId,
    activeChannelIdRef, activeConversationIdRef, translationPreferencesLoaded, targetLanguage, effectiveTargetLanguage,
    setTranslations, resetMessageChanges, pendingSend, setMessageDrafts, setConversations, refreshConversations,
    tabRef, messagesScrollRef, purgeConversation, conversations, tab,
    prefetchChat, conversationTranslationOverrides, friends, refreshFriendConnections, setActiveConversationId,
    actionLocks, setGroupMemberViewOpen, chatListQuery, chatListFilter, categoryId: conversationCategories.selected,
    phoneSearchLayout, desktopSection, globalSearch, chatSearchJump, lastScrolledSearchJump,
  });
  const {
    messages, setMessages, setHasMoreMessages, setMessagesLoadingMore, messagesPagingBusy,
    pendingMessageScrollRestore, setGroupSettingsOpen, setGroupMembers, setGroupBusy, activeGroupMember,
    refreshGroupMembers, pinnedMessages, pinBusy, refreshPinnedMessages, clearPinnedMessages, toggleMessagePin,
    toggleConversationPin, conversationListSearch, conversationSearching, chatQuickSearch, resetHistoryOnLogout,
  } = chatRoom;
  const name = session?.user.username || "";
  const displayConversations = useMemo(
    () => withContactNicknames(conversations, contactMetadata),
    [conversations, contactMetadata],
  );
  const activeConversation =
    displayConversations.find((item) => item.id === activeConversationId) ||
    null;
  const routeConversationId = chatConversationIdFromPath(routeLocation.pathname);
  const onRouteConversationUnavailable = useCallback(() => {
    setNotice("Hội thoại không tồn tại hoặc bạn không có quyền truy cập.", "warning");
    navigate(TAB_PATH.chat, { replace: true });
  }, [navigate, setNotice]);
  const onRouteConversationError = useCallback(() => {
    setNotice("Chưa tải được hội thoại từ liên kết. Kiểm tra kết nối và thử tải lại.", "warning");
  }, [setNotice]);
  useChatRouteConversation({
    conversationId: routeConversationId,
    known: activeConversation?.id === routeConversationId,
    sessionId: session?.sessionId ?? null,
    sessionRef,
    request: apiFetch,
    setConversations,
    revokedIds: revokedConversationIds,
    membershipIds: membershipSnapshot,
    onUnavailable: onRouteConversationUnavailable,
    onError: onRouteConversationError,
  });
  const activeConversationTypeRef = useLatest(activeConversation?.type ?? null);

  const { groupChannelUnreadAvailable } = useGroupChannelLiveSync({
    groupConversationId: activeConversation?.type === "group" ? activeConversation.id : null,
    sessionToken: session?.token ?? null,
    request: apiFetch,
    setGroupChannelState,
    setChannelSelection,
    setConversations,
    setNotice,
  });
  const groupActivities = useGroupActivities(activeConversation?.type === 'group' ? activeConversation.id : null, session?.sessionId, apiFetch);
  const chatPresentation = useActiveChatPresentation({
    activeConversation, activeConversationId, selectedChannelId, userId: session?.user.id,
    pinnedMessages, activities: groupActivities.activities, events: groupActivities.events, groupActivityViewedId, messages, reactionPreviews,
  });
  const {
    conversationBlocked, viewedGroupActivity, chatFriend,
  } = chatPresentation;
  const chatFriendRelationship = chatFriend
    ? friendRelationship(chatFriend.id)
    : "none";

  const friendTaggedNames = useMemo(
    () => Object.fromEntries(friends.map(friend => [friend.username, friend.displayName || friend.username])),
    [friends],
  );
  const { visiblePosts, visibleProfilePosts, feedRoutePostId, activePost } = useFeedPostSurface({
    posts, profilePosts, likePreviews, tab, pathname: routeLocation.pathname, search: routeLocation.search,
    activePostId, detailCommentId, routedPost, savedPosts, searchPosts: postSearch.posts, followingPosts: followingFeed.posts,
  });

  const { activeStory, viewerStories, viewerLoadState, retryViewer } = useStoryViewerSurface({
    sessionId: session.sessionId, isStoryReply, activeStoryId, request: apiFetch, stories, storyLoadState, refreshStories,
  });
  const { effectiveAppLocale, languageOptions, selectedLanguage, visibleLanguageOptions, visibleLocaleOptions, visibleTranslationSettingsOptions, selectedAppLanguage, t, uiLocaleContext } = useLanguagePresentation({
    appLocale, targetLanguage, languageSearch, localeSearch, translationSettingsSearch, uiBundle,
  });

  const { connectUrl, copyInviteLink, openConnectSurface, shareMyProfile } = useInviteSharing({ setActiveConversationId, setFriendQuery, setNewChatMode, setQuickCreateOpen, setTab });

  const feedMutations = useFeedMutationRuntime({
    data: feedData, ui: feedUi, profile: profileState, actionLocks, friends, mediaUploading, name,
    tab, desktopProfileOverview, sessionId: session.sessionId, visiblePosts, visibleProfilePosts,
  });
  const {
    removeFeedPost, syncFeedPost, loadProfilePosts, createPost, editingPost, openEditPost, postSubmitError,
    setPostSubmitError, postAttachments, postBackground, postEditBusy, postFeelingId, postTaggedFriends, postText,
    postVisibility, postTopic, setPostTopic, restoreDraftAfterEdit, setPostAttachments, setPostBackground,
    setPostFeelingId, setPostTaggedFriends, setPostText, setPostVisibility, setShowPostBackgrounds,
    showPostBackgrounds, like, addComment, manageFeedComment, reportFeedComment, setCommentLike,
    closeFeedCommentDetail, closeFeedPostDetails, replaceFeedPostDetails, focusedCommentRootId,
    openFeedCommentDetail, openFeedCommentThread, openFeedPostDetails, resetDraftOnLogout,
  } = feedMutations;

  const { clearActiveConversationHistory, clearSelectedConversationHistory } = useConversationHistory({ activeConversationId, activeConversationIdRef, conversations, historyActionBusy, refreshConversations, onHistoryCleared: (id) => {
    if (routeConversationId === id) navigate(TAB_PATH.chat, { replace: true });
    removeClearedConversation(id);
    conversationCategories.removeClearedConversation(id);
    conversationListSearch.retry();
  }, responseCache, setActiveConversationId, setConversationDetailsOpen, setHasMoreMessages, setHistoryActionBusy, setMessageSearchOpen, setMessages, setReplyingTo, setSharedContentOpen, setTranslations });
  const { notificationBusyId, toggleConversationNotifications } = useConversationNotificationToggle({ apiFetch, setConversations, setNotice });
  const { createGroupChannel, selectGroupChannel, refreshGroupChannels, updateChannelAvatar } = useGroupChannels({ activeChannelIdRef, activeConversation, activeGroupMember, groupChannelBusy, groupChannels, setConversations, messageScrollAtBottomRef: messageScrollAtBottom, setChannelSelection, setChatSearchJump, setConversationDetailsOpen, setGroupChannelBusy, setGroupChannelState, setHasMoreMessages, setMessageActionId, setMessageSearchOpen, setReplyingTo });
  const { createDirect, openDirectByUsername } = useDirectConversations({ actionLocks, directUsername, membershipEventSequenceRef: membershipEventSequence, membershipSnapshot, refreshConversations, revokedConversationIds, setActiveConversationId: selectRoutedConversation, setChatCreateError, setConversations, setDesktopSection, setDirectUsername, setFriendQuery, setFriendResults, setGlobalSearch, setNewChatMode, setTab, setTranslations });
  const { createGroup } = useGroupCreation({ actionLocks, membershipEventSequenceRef: membershipEventSequence, membershipSnapshot, refreshConversations, revokedConversationIds, setActiveConversationId: selectRoutedConversation, setChatCreateError, setConversations, setFriendQuery, setNewChatMode, setTab });

  const { changeAppLocale, changeAutoTranslate, changeTargetLanguage, saveConversationTranslationSettings, translateMessage } = useTranslationActions({ activeChatTranslationSettings, activeConversationId, activeConversationIdRef, apiFetch, appLocale, autoTranslate, conversationTranslationOverrides, effectiveTargetLanguage, preferenceRevision, advancePreferenceRevision, session, sessionRef, setAppLocale, setAutoTranslate, setConversationTranslationOverrides, setLanguageSearch, setLocalePickerOpen, setLocaleSearch, setManuallyTranslated, setNotice, setTargetLanguage, setTranslationFailures, setTranslationMenuOpen, setTranslationOriginals, setTranslationPending, setTranslationPickerOpen, setTranslations, setTranslationSettingsSearch, targetLanguage, translationAttempted, translationFailures, translationLanguageRef, translations });

  const { addChatFiles, addFeedFiles, setMessageAttachments } = useMediaUploads({ activeConversationId, channelDraftKey, mediaUploadAbort, mediaUploading, messageAttachments, messageSending, pendingPost, postAttachments, selectedChannelId, session, sessionRef, setChannelDrafts, uploadMediaFiles, setMessageDrafts, setNotice, setPostAttachments });

  const { copyMessageContent } = useMessageClipboard({ setMessageActionId, setNotice });

  const pushState = usePushController({
    apiFetch, installPrompt, isStandalone, messageSound, messageSoundEnabledRef,
    session, setInstallPrompt, setMessageSoundEnabled, setNotice,
  });
  const {
    togglePush, pushBusy, showPushPrompt, dismissPushPrompt,
  } = pushState;

  const { findNearby, stopNearby } = useNearbyDiscovery({ apiFetch, nearbyBusy, nearbyRadiusKm, nearbyRequest, session, sessionRef, setNearbyBusy, setNearbyResultRadiusKm, setNearbyScanning, setNearbyUntil, setNearbyUsers, setNotice });

  useConversationViewReset(activeConversationId, {
    activeConversationIdRef,
    messageScrollAtBottom,
    messagesPagingBusy,
    setHasMoreMessages,
    setMessagesLoadingMore,
    setGroupMembers,
  });


  const { saveProfileIdentity, updateProfileImage } = useProfileIdentityActions({
    session, sessionRef, apiFetch, saveSession, setNotice, uploadMediaFiles,
    onLoadError: () => setStatus("Đang kết nối lại..."),
    isProfileDesktop,
    profileSaving,
    profileBusy,
    profileDisplayNameDraft,
    profileUsernameDraft,
    profileBioDraft,
    profileCityDraft,
    profilePublicDetailsDraft,
    setProfileMedia,
    setProfileDisplayNameDraft,
    setProfileUsernameDraft,
    setProfileBioDraft,
    setProfileCityDraft,
    setProfilePublicDetailsDraft,
    setProfileSaving,
    setProfileBusy,
    setProfileEditorOpen,
  });


  useLanguagePreferencesLifecycle({
    session,
    apiFetch,
    preferenceRevision,
    setTranslationPreferencesLoaded,
    setAutoTranslate,
    setTargetLanguage,
    setAppLocale,
  });

  useDocumentLocale(effectiveAppLocale);

  useAuthedDeepLinks({
    token: session.token,
    ownUsername: session.user.username,
    openVisitor,
    openMessage: (conversationId, messageId) => {
      setDesktopSection(null);
      setChatSearchJump(messageId === null ? null : {
        conversationId, messageId, revision: nextChatSearchJumpRevision(),
      });
      setActiveConversationId(conversationId);
    },
  });

  const contactSearchResults = mergeContactSearchResults(friendQuery, friends, friendRequests, friendResults);

  function friendRelationship(userId: number) {
    return selectFriendRelationship(userId, friends, friendRequests);
  }

  useContactSurfaceLifecycle({
    token: session.token, tab, desktopSection, newChatMode, chatFriendId: chatFriend?.id,
    refreshFriendConnections, clearFriendConnections, setBlockedUsers, setBlockedOpen, setBlockedError,
  });

  useFriendSearchRequests({
    sessionToken: session?.token,
    sessionId: session?.sessionId,
    tab,
    desktopSection,
    newChatMode,
    friendQuery,
    friendSearchRetry,
    apiFetch,
    setFriendResults,
    setFriendSearching,
    setFriendSearchError,
  });

  function purgeConversation(id: number) {
    revokeConversationMembership(id, {
      responseCache,
      revokedConversationIds,
      membershipSnapshot,
      membershipEventSequence,
      activeConversationIdRef,
      setConversations,
      setMessageDrafts,
      setActiveConversationId,
      setHasMoreMessages,
      setGroupMembers,
      setGroupSettingsOpen,
      setSharedContentOpen,
      setTranslations,
      setReplyingTo,
      setMessageActionId,
      setNotice,
    });
  }

  function closeProfileTimeline() {
    setProfileTimelineOpen(false);
    requestAnimationFrame(() => profileIdentityRef.current?.focus());
  }

  function logout(revoke = true, clearStorage = true) {
    createAppLogout({
      resetInboxOnLogout,
      resetHistoryOnLogout,
      resetDraftOnLogout,
      resetCollectionsOnLogout: feedData.resetCollectionsOnLogout,
      resetProfileVisitOnLogout: () => resetProfileVisitOnLogout(profileState),
      resetProfilePostsOnLogout: () => resetProfilePostsOnLogout(profileState),
      resetPagingOnLogout: feedData.resetPagingOnLogout,
      setNearbyUsers,
      setNearbyUntil,
      setNearbyBusy,
      setNearbyScanning,
      closeOutboxForLogout,
      setActiveConversationId,
      setOutgoingMessage,
      setPendingPost,
      setPendingComments,
      setLikePreviews,
      setReactionPreviews,
      setMessageSending,
      setGroupBusy,
      setProfileBusy,
      setProfileSaving,
      setStoryBusy,
      resetMediaUpload,
      setFriendBusyIds,
      setFriendActionBusy,
      setMessageDrafts,
      setFriends,
      setFriendRequests,
      setFriendMenuId,
      setFriendPreview,
      setFeedComposerOpen,
      setProfileEditorOpen,
      setPostSubmitError,
      setActiveStoryId,
      setCommentEditors,
      setPostAttachments,
      setTranslations,
      nearbyRequest,
      pendingSend,
      actionLocks,
      pendingRequests,
      mutationRequests,
      messageReceipts,
      messageSound,
      preferenceRevision,
      sendingRef,
      friendActionRef,
      feedRevision,
      visitorUsername,
      navigate,
      sessionRef,
      endSession,
      setNotice,
    })(revoke, clearStorage);
  }
  const { fetchAccountSessions, revokeAccountSessions } = useAccountSessions({ logout, managedSessions, sessionRef, sessionsBusy, setManagedSessions, setNotice, setSessionsBusy, setSessionsError, setSessionsOpen });



  useSessionKeepalive(session?.sessionId ?? null, sessionRef, sessionClient, setStatus);

  const nativeNotifications = useDesktopNotifications({
    session,
    sessionRef,
    apiFetch,
    checkSession: sessionClient.check,
    activeConversationId,
    tab,
    sound: messageSoundEnabled,
    onError: (message) => setNotice(message, "warning"),
    onOpen: (conversation) => {
      restoreConversationFromNotification(conversation, {
        revokedConversationIds,
        membershipSnapshot,
        setConversations,
        switchTab,
        selectConversation: selectRoutedConversation,
      });
    },
  });

  useUnreadDocumentTitle(nativeNotifications.unreadCount);

  useAppRealtime({
    onCategoryAssignmentChanged: conversationCategories.applyAssignment,
    onCategoriesChanged: () => {
      void conversationCategories.refreshCategories();
      conversationCategories.refreshFiltered();
    },
    refreshCategoryConversations: conversationCategories.refreshFiltered,
    responseCache,
    expireSession: () => {
      logout(false);
      setNotice(
        "Phiên đăng nhập đã bị thu hồi. Vui lòng đăng nhập lại.",
        "warning",
      );
    },
    checkSession: sessionClient.check,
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
    onMessageConfirmed: confirmOutgoingMessage,
  });

  useFeedRefreshInterval({
    enabled: tab === "feed" && Boolean(session?.token),
    sessionId: session?.sessionId ?? null,
    sessionToken: session?.token ?? null,
    refreshPosts: () => refreshPosts({ preserveOrder: feedPostIdFromPath(routeLocation.pathname) !== null || !feedViewRef.current || feedViewRef.current.scrollTop > 0 }),
    refreshStories,
  });

  useIncomingMessageAutoTranslation({
    enabled: effectiveAutoTranslate,
    preferencesLoaded: translationPreferencesLoaded,
    messages,
    targetLanguage: effectiveTargetLanguage,
    userId: session?.user.id ?? null,
    sessionId: session?.sessionId ?? null,
    activeConversationId,
    translations,
    attempted: translationAttempted,
    translateMessage,
  });

  const chatMutations = useChatMutationRuntime({
    activeConversationId, conversationBlocked, mediaUploading, messageSending, messageText, messageAttachments,
    activeChannelIdRef, activeConversationIdRef, chatOutboxRef, chatOutboxSession, messageChanges, refreshConversations,
    retryOutboxBusyRef: retryOutboxBusy, sendingClientIDs, setMessages, updateChatOutbox, uploadMediaFiles,
    channelDraftKey, draft, ownSendScrollConversationRef: ownSendScrollConversation, replyingTo, selectedChannelId,
    sendingRef, setChannelDrafts, setChatOnline, setMessageDrafts, setReplyingTo, actionLocks, setTranslations, setReactionPreviews,
  });
  const {
    retryQueuedChatMessages, editOwnMessage, recallOwnMessage, toggleReaction,
  } = chatMutations;
  const { cancelStory, createStory, deleteStory, pendingStory, replyToStory, reportStory, retryStory, shareStory } = useStoryActions({ refreshStories, mediaUploading, name, retryQueuedChatMessages, setActiveStoryId, setChatOnline, setStories, setStoryBusy, setStoryDraft, storyBusy, updateChatOutbox, uploadMediaFiles });
  const pendingStoryView = selectPendingStoryView(pendingStory, mediaUploading, mediaUploadProgress);
  const openOwnStory = createOpenOwnStory(stories, name, setActiveStoryId);

  const { actOnFriend, blockContact, changePersonalContact, declineFriendRequest, loadBlockedUsers, openBlockedFriendConversation, removeAcceptedFriend, reportContact, unblockContact } = useContactActions({ apiFetch, blockedBusy, contactMetadata, conversations, friendActionRef, friendBusyIds, friendRelationship, friends, friendSyncRequest: friendSyncRequestRef, openDirectByUsername, refreshConversations, refreshFriendConnections, session, sessionRef, setActiveConversationId: selectRoutedConversation, setBlockedBusy, setBlockedError, setBlockedOpen, setBlockedUsers, setContactMetadata, setConversations, setDesktopSection, setFriendActionBusy, setFriendBusyIds, setFriendMenuId, setFriendPreview, setFriendRequests, setFriendResults, setFriends, setNotice, setTab });

  useChatOutboxReconnect({
    sessionId: session?.sessionId ?? null,
    retryQueuedMessages: retryQueuedChatMessages,
    setChatOnline,
  });

  useChatOutboxReceiptReconciliation({
    messages,
    sessionId: session?.sessionId ?? null,
    userId: session?.user.id ?? null,
    chatOutboxRef,
    updateChatOutbox,
  });

  const unreadTotal = nativeNotifications.unreadCount ?? 0;
  const { notificationConversations, notificationItemCount, notificationBadgeText } = useNotificationPresentation({
    sessionId: session?.sessionId ?? null, request: apiFetch, conversations, active: tab === "notifications", friendRequests, postMentions,
  });
  const normalizedSearch = feedQuery.trim().toLocaleLowerCase("vi-VN");
  const { visibleConversations, chatListConversations, sortedChatListConversations } = selectConversationRail({
    displayConversations, category: conversationCategories, revokedIds: revokedConversationIds.current,
    membershipIds: membershipSnapshot.current, search: conversationListSearch, query: chatListQuery, filter: chatListFilter, contactMetadata,
  });

  const searchedPosts = selectDisplayedFeedPosts({
    searchActive: feedSearchActive,
    searchPosts: postSearch.posts,
    savedPosts,
    followingPosts: followingFeed.posts,
    visiblePosts,
    filter: feedFilter,
    likePreviews,
  });
  const { openChatQuickContact, openChatQuickHit } = useChatQuickSelectionActions({
    setQuickSearchOpen,
    setGlobalSearch,
    setChatSearchJump,
    setConversations,
    selectConversation: selectRoutedConversation,
    openDirectByUsername,
    nextRevision: nextChatSearchJumpRevision,
    setTranslations,
    setTranslationOriginals,
  });
  const openMentionPost = createOpenMentionPost({
    isCurrentMentionVisit,
    apiFetch,
    setPosts,
    setFeedCommunitiesOpen,
    setTab,
    navigate,
    readPostMention,
    setNotice,
    feedPostPath,
  });

  const navigateTab = createAppTabSwitch({
    setDesktopSection,
    setFeedCommunitiesOpen,
    setTranslationSettingsConversationId,
    setProfileEditorOpen,
    activePostId,
    setActivePostId,
    routeLocation,
    navigate,
    setQuickSearchOpen,
    setTab,
    setQuickCreateOpen,
    setGlobalSearch,
    setActiveConversationId,
    setFriendQuery,
  });

  const { discardDesktopProfileEdits, mobileEditor, switchTab } = createProfileEditorPresentation({
    state: profileState, name, sessionDisplayName: session.user.displayName, hasEmail: Boolean(session.user.email),
    mediaUploading, saveProfileIdentity, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, navigateTab,
  });

  const profileIdentityForm = (
    <ProfileIdentityForm
      saveProfileIdentity={saveProfileIdentity}
      t={t}
      profileDisplayNameDraft={profileDisplayNameDraft}
      setProfileDisplayNameDraft={setProfileDisplayNameDraft}
      profileUsernameDraft={profileUsernameDraft}
      setProfileUsernameDraft={setProfileUsernameDraft}
      profileSaving={profileSaving}
      profileMedia={profileMedia}
      cityDraft={profileCityDraft}
      setCityDraft={setProfileCityDraft}
      publicDetailsDraft={profilePublicDetailsDraft}
      setPublicDetailsDraft={setProfilePublicDetailsDraft}
    />
  );
  const profilePrivacyControls = (
    <PrivacyControls
      privacyLoading={privacyLoading}
      privacyError={privacyError}
      setPrivacyRetry={setPrivacyRetry}
      privacy={privacy}
      privacyBusy={privacyBusy}
      changePrivacy={changePrivacy}
    />
  );
  const postComposer = (
    <PostComposerPresenter
      props={{
        name,
        createPost,
        editingPost,
        editBusy: postEditBusy,
        postComposerRef,
        postBackground,
        pendingPost,
        postText,
        setPostText,
        taggedFriends: postTaggedFriends,
        setTaggedFriends: setPostTaggedFriends,
        feelingId: postFeelingId,
        setFeelingId: setPostFeelingId,
        feedAlbumInputRef,
        addFeedFiles,
        postAttachments,
        setPostAttachments,
        mediaUploading,
        showPostBackgrounds,
        setShowPostBackgrounds,
        postVisibility: editingPost?.communityId ? 'private' : postTopic !== null ? 'public' : postVisibility,
        setPostVisibility,
        postTopic,
        setPostTopic,
        setPostBackground,
        submitError: postSubmitError,
        checkInOpen: feedCheckInOpen,
        checkInLocation: feedCheckInLocation,
        setCheckInLocation: setFeedCheckInLocation,
        setCheckInOpen: setFeedCheckInOpen,
        uploadProgress: mediaUploadProgress,
      }}
      friends={friends}
      profileDisplayName={profileMedia?.displayName}
      sessionDisplayName={session.user.displayName}
      profileComposerOpen={profileComposerOpen}
      feedComposerOpen={feedComposerOpen}
      cancelUpload={() => mediaUploadAbort.current?.abort()}
    />
  );

  const { openPostDetailProfile, renderPostDiscussion, refreshAfterRepost, renderPosts } = createFeedSurfacePresentation({
    discussionOptions: {
      sessionId: session.sessionId, sortOrder: commentSortOrder, pendingComments, commentEditors, setCommentEditors,
      api: API, token: session.token, targetLanguage, translationPreferencesLoaded, currentUser: name,
      addComment, openCommentDetail: openFeedCommentDetail, uploadCommentMedia: file => uploadMediaFiles([file], "feed"),
      manageFeedComment, reportFeedComment, setCommentLike,
    },
    card: {
      name, onAuthorOpen: openVisitor, ownDisplayName: profileMedia?.displayName || session.user.displayName || name,
      apiFetch, syncFeedPost, removeFeedPost, setNotice, token: session.token, translationPreferencesLoaded, targetLanguage,
      likePreviews, like, onEditPost: openEditPost, onShareToChat: openPostShare, taggedNames: friendTaggedNames,
    },
    friends, openVisitor, replaceFeedPostDetails, openFeedCommentThread,
    onReactionUsers: post => setReactionTarget({ kind: 'post', id: post.id, reactions: post.reactions }),
    refreshPosts, refreshFollowing: followingFeed.refresh, retrySearch: postSearch.retry, loadProfilePosts, tab, feedFilter, feedSearchActive,
  });

  const contactsContent = (
    <ContactsView
      screen={contactsScreen}
      onScreenChange={setContactsScreen}
      mobileSearch={phoneSearchLayout && (tab === 'contacts' || (desktopSection === 'calls' && routeLocation.pathname === '/calls/directory')) ? { query: mobileQuery, onQuery: setMobileQuery } : undefined}
      friendQuery={friendQuery}
      setFriendQuery={setFriendQuery}
      friendSearching={friendSearching}
      friendSearchError={friendSearchError}
      setFriendSearchRetry={setFriendSearchRetry}
      contactSearchResults={contactSearchResults}
      friendRelationship={friendRelationship}
      friendBusyIds={friendBusyIds}
      actOnFriend={actOnFriend}
      setFriendMenuId={setFriendMenuId}
      friendMenuId={friendMenuId}
      blockContact={blockContact}
      unblockContact={unblockContact}
      onOpenBlockedChat={(id) => { void openBlockedFriendConversation(id) }}
      reportContact={reportContact}
      friendRequests={friendRequests}
      suggestions={friendResults}
      suggestionsLoading={friendSearching && friendResults.length === 0}
      suggestionsError={friendSearchError}
      onRetrySuggestions={() => setFriendSearchRetry(value => value + 1)}
      onSettings={() => navigate("/settings/privacy")}
      declineFriendRequest={declineFriendRequest}
      friends={friends}
      friendsLoading={friendSyncBusy && friendSyncSessionId !== session.sessionId}
      friendsError={friendSyncError}
      onRetryFriends={() => void refreshFriendConnections()}
      contactMetadata={contactMetadata}
      openDirectByUsername={openDirectByUsername}
      setFriendPreview={setFriendPreview}
      changePersonalContact={changePersonalContact}
      removeAcceptedFriend={removeAcceptedFriend}
      connectionUrl={connectUrl()}
      onScanQr={() => setQrOpen("scan")}
      embeddedInCalls={tab === "chat" && desktopSection === "calls"}
      callConversations={tab === "chat" && desktopSection === "calls" ? displayConversations : undefined}
      onOpenCallChat={(id) => { setDesktopSection(null); selectRoutedConversation(id); }}
    />
  );

  const searchInConversationList = phoneSearchLayout && tab === "chat" &&
    desktopSection === null && translationSettingsConversationId === null;
  const mobileChatHeader = searchInConversationList;
  const canSearchChannels = mobileChatHeader && activeConversation?.type === "group" && activeConversation.hasTopics === true;
  const searchTarget = canSearchChannels && mobileChatSurface !== "conversations" ? "channels" : "conversations";
  const chatHeaderSearch = mobileChatHeader ? {
    ...mobileHeaderSearch!,
    query: searchTarget === "channels" ? mobileChannelQuery : mobileQuery,
    onQuery: searchTarget === "channels" ? setMobileChannelQuery : setMobileQuery,
    target: searchTarget,
    onClose: () => { setMobileQuery(""); setMobileChannelQuery(""); },
  } : undefined;
  const quickSearchControl = (
    <AppQuickSearch
      tab={tab}
      mobile={chatHeaderSearch ?? (phoneSearchLayout && (translationSettingsConversationId !== null || routeLocation.pathname.endsWith('/translation') || (tab === 'feed' && feedRoutePostId > 0)) ? null : mobileHeaderSearch)}
      onMobileOpen={mobileChatHeader ? () => mobileChatHeaderActionsRef.current?.prepareSearch() : undefined}
      anchorRef={quickSearchAnchorRef}
      friendQuery={friendQuery}
      globalSearch={globalSearch}
      conversationSearching={conversationSearching}
      quickSearchOpen={quickSearchOpen}
      setQuickSearchOpen={setQuickSearchOpen}
      setFriendQuery={setFriendQuery}
      setGlobalSearch={setGlobalSearch}
      setTab={setTab}
      navigate={navigate}
      results={chatQuickSearch.results}
      loading={chatQuickSearch.loading}
      error={chatQuickSearch.error}
      retry={chatQuickSearch.retry}
      onContact={openChatQuickContact}
      onHit={openChatQuickHit}
    />
  );

  return (
    <UiLocaleContext.Provider value={uiLocaleContext}>
    <AppLayout
      interpretation={{ request: apiFetch, initialTarget: targetLanguage, accountId: session.user.id }}
      activeTab={tab}
      className={`app-shell modern-shell app-layout ${tab === "contacts" || tab === "notifications" ? "friends-layout-active" : ""} ${tab === "chat" && activeConversation && !desktopSection ? "conversation-open" : ""} ${tab === "chat" && !desktopSection && translationSettingsConversationId === null ? "chat-rail-screen" : ""}`}
      sidebar={
        <AppSidebar
        t={t}
        tab={tab}
        section={tab === "chat" ? desktopSection : null}
        username={session.user.username}
        displayName={
          profileMedia?.displayName ||
          session.user.displayName ||
          session.user.username
        }
        unreadTotal={unreadTotal}
        notificationCount={notificationItemCount}
        feedSaved={feedFilter === "saved"}
        settingsActive={desktopProfileSettings}
        searchActive={isSearchResultsRoute}
        onSearch={() => navigate(ROUTE.search)}
        onNavigate={switchTab}
        onScreenshot={screenshot.captureWithoutWindow}
        screenshotBusy={screenshot.busy}
        onSaved={() => {
          switchTab("feed");
          setFeedFilter("saved");
        }}
        onSettings={() => {
          switchTab("profile");
          navigate(ROUTE.settings);
          setProfileTimelineOpen(false);
        }}
      />
      }
      overlays={
        <AppShellOverlays
          qr={qrOpen ? {
            username: session.user.username,
            displayName: session.user.displayName || session.user.username,
            url: connectUrl(),
            initialMode: qrOpen,
            onClose: () => setQrOpen(null),
            onConnect: (username) => {
              setQrOpen(null);
              openVisitor(username);
            },
          } : null}
          upload={{
            progress: mediaUploading ? mediaUploadProgress : null,
            onCancel: () => mediaUploadAbort.current?.abort(),
          }}
          group={newChatMode === "group" ? {
            ownerId: session.user.id,
            friends: friends.filter((friend) => friend.status === "accepted"),
            query: friendQuery,
            onQuery: setFriendQuery,
            onCreate: async (groupName, usernames) => { await createGroup(groupName, usernames); },
            error: chatCreateError,
            onClose: () => {
              setNewChatMode("none");
              setFriendQuery("");
              setChatCreateError("");
            },
          } : null}
        />
      }
      // Search and mobile profile settings own their headers.
      header={visitorUsername || isSearchResultsRoute || tab === "market" || Boolean(mobileSettingsScope && mobileSettingsView) || (tab === "profile" && desktopProfileOverview && !profileEditorOpen) ? null : (
        <AppShellHeader
          mobileChatHeader={mobileChatHeader}
          quickSearch={quickSearchControl}
          title={{
            tab,
            searchResults: isSearchResultsRoute,
            desktopSection,
            translationSettingsOpen: translationSettingsConversationId !== null,
            groupWorkspaceMode,
            groupCreateStep,
            activeConversationName: activeConversation?.name,
            contactsDirectory: contactsScreen !== "invitations",
            contactsOverview: contactsScreen === "overview",
            profileSettings: desktopProfileSettings,
            profileDesktop: isProfileDesktop,
            profileEditing: Boolean(desktopProfileOverview && profileEditorOpen),
          }}
          feedTabs={{
            filter: feedFilter,
            onChange: (next) => { setFeedCommunitiesOpen(false); setFeedFilter(next); },
          }}
          account={{
            username: name,
            displayName: userLabel(profileMedia?.displayName || session.user.displayName, name),
            onClick: tab === "profile"
              ? () => {
                  setDesktopProfileSettings(true);
                  setProfileTimelineOpen(false);
                }
              : () => switchTab("profile"),
          }}
          actions={{
            notificationCount: notificationItemCount,
            notificationBadgeText,
            onOpenNotifications: () => switchTab("notifications"),
            chat: {
                mobileMenu: mobileChatHeader ? {
                  categoryControls: <ConversationCategories model={conversationCategories} manageOnly />,
                  filter: chatListFilter,
                  onFilterChange: setChatListFilter,
                  onToggleRail: activeConversation ? () => mobileChatHeaderActionsRef.current?.toggleRail() : undefined,
                } : undefined,
                quickCreateOpen,
                onScanQr: () => setQrOpen("scan"),
                onCreateCommunity: () => {
                  setChatCreateError("");
                  setGroupCreateStep(1);
                  setGroupWorkspaceMode("create");
                  setQuickCreateOpen(false);
                },
                onToggleQuickCreate: () => setQuickCreateOpen((current) => !current),
                onCloseQuickCreate: () => setQuickCreateOpen(false),
                onConnect: () => openConnectSurface(),
                onNewDirect: () => {
                  setNewChatMode("direct");
                  setQuickCreateOpen(false);
                },
                onNewGroup: () => {
                  setFriendQuery("");
                  setChatCreateError("");
                  setNewChatMode("group");
                  setQuickCreateOpen(false);
                },
            },
            feed: {
                communitiesOpen: feedCommunitiesOpen,
                onToggleCommunities: () => {
                  if (!feedCommunitiesOpen) {
                    setActivePostId(null);
                    setFeedComposerOpen(false);
                    setFeedCheckInOpen(false);
                  }
                  setFeedCommunitiesOpen((current) => !current);
                },
            },
            profile: {
                onNewPost: () => {
                  setDesktopProfileSettings(false);
                  setProfileComposerOpen(true);
                },
            },
            notifications: {
                onNewPost: () => {
                  switchTab("feed");
                  setFeedComposerOpen(true);
                },
            },
            contacts: {
                onAddFriend: () => {
                  setTab("chat");
                  setNewChatMode("friends");
                },
            },
          }}
        />
      )}
      beforePage={<AppShellNotices
        showPushPrompt={showPushPrompt}
        pushBusy={pushBusy}
        notice={notice}
        onDismissPushPrompt={dismissPushPrompt}
        onEnablePush={() => void togglePush()}
        onDismissNotice={dismissNotice}
      />}
      outletContext={{
        frameClassName: tab === "chat" && activeConversation ? "mobile-conversation-open" : "",
        ...createSecondaryPageSlots({
          notifications: {
            actOnFriend,
            conversations: notificationConversations,
            declineFriendRequest,
            friendBusyIds,
            friendRequests,
            globalSearch: phoneSearchLayout ? (tab === 'notifications' ? mobileQuery : '') : globalSearch,
            openMentionPost,
            openVisitor,
            postMentions,
            readPostMention,
            manageNotification,
            setActiveConversationId: selectRoutedConversation,
            setContactsScreen,
            setDesktopProfileSettings,
            setProfileTimelineOpen,
            switchTab,
          },
          contacts: {
            contactsContent,
            conversations: displayConversations,
            friends,
            incomingRequests: friendRequests.filter(friend => friend.direction === "incoming").length,
            request: apiFetch,
            userId: session.user.id,
            token: session.token,
            targetLanguage,
            friendQuery,
            setFriendQuery,
            mobileSearch: phoneSearchLayout && tab === 'contacts' ? { query: mobileQuery, onQuery: setMobileQuery } : undefined,
            onOpenChat: (id) => { switchTab("chat"); selectRoutedConversation(id); },
            onNavigate: switchTab,
          },
          search: {
            request: apiFetch,
            sessionId: session.sessionId,
            onOpenProfile: username => openVisitorProfile(username),
            onOpenPost: postId => openFeedPostDetails(postId),
            renderPosts: (items, onOpen) => renderPosts(items, false, onOpen),
          },
          discover: {
            request: apiFetch,
            sessionId: session.sessionId,
            actOnFriend,
            findNearby,
            friendActionBusy,
            friendRelationship,
            globalSearch: phoneSearchLayout ? (tab === 'discover' ? mobileQuery : '') : globalSearch,
            scopedHeaderSearch: phoneSearchLayout,
            nearbyBusy,
            nearbyRadiusKm,
            nearbyResultRadiusKm,
            nearbyScanning,
            nearbyUntil,
            nearbyUsers,
            setGlobalSearch: phoneSearchLayout ? setMobileQuery : setGlobalSearch,
            setNearbyRadiusKm,
            stopNearby,
          },
          market: {
            searchQuery: globalSearch,
            apiFetch,
            session,
            switchTab,
          },
        }),
        profile: visitorUsername ? (<VisitorProfile
          key={session.sessionId + ":" + visitorUsername}
          username={visitorUsername}
          mobile={!isProfileDesktop}
          friendOnline={friends.some((friend) => friend.username === visitorUsername.toLowerCase()
            && friend.status === "accepted" && !friend.blockedByMe && !friend.blockedByOther && friend.online)}
          request={apiFetch}
          currentUser={name}
          token={session.token}
          targetLanguage={translationPreferencesLoaded ? targetLanguage : ""}
          relationship={friendRelationship}
          friendBusy={friendActionBusy}
          onFriend={actOnFriend}
          onRemoveFriend={(friend) => removeAcceptedFriend(friend, { keepProfileOpen: true })}
          onMessage={async (username) => {
            await openDirectByUsername(username);
          }}
          onReactionUsers={(post) => setReactionTarget({kind: "post", id: post.id, reactions: post.reactions})}
          onOpenOriginal={openFeedPostDetails}
          onRepostChanged={refreshAfterRepost}
          onShareToChat={openPostShare}
          onPostOpen={(post) => {
            setPosts((current) => [
              post,
              ...current.filter((item) => item.id !== post.id),
            ]);
            setActivePostId(post.id);
          }}
          onUpdated={syncFeedPost}
          onUserOpen={openVisitor}
          onEditPost={openEditPost}
          taggedNames={friendTaggedNames}
          updates={posts}
          onDeleted={removeFeedPost}
          feedback={setNotice}
        />) : <>
        {desktopProfileOverview && (
          <ProfileOverviewSection
          {...createProfileOverviewSectionBindings({ state: profileState, privacy: privacyState })}
          apiFetch={apiFetch}
          discardDesktopProfileEdits={discardDesktopProfileEdits}
          friends={friends}
          loadProfilePosts={loadProfilePosts}
          mediaUploading={mediaUploading}
          name={name}
          openVisitor={openVisitor}
          onCreateStory={() => setStoryDraft({ kind: "choose" })}
          onViewStory={openOwnStory}
          pendingPost={pendingPost}
          postDraft={postText}
          onCreateMediaPost={(files) => { setProfileComposerOpen(true); void addFeedFiles(files); }}
          onCheckIn={() => { setFeedCheckInOpen(true); setProfileComposerOpen(true); }}
          storyBusy={storyBusy || mediaUploading === 'story'}
          publicDetailsDraft={profilePublicDetailsDraft}
          setPublicDetailsDraft={setProfilePublicDetailsDraft}
          renderPosts={renderPosts}
          saveProfileIdentity={saveProfileIdentity}
          session={session}
          setActivePostId={setActivePostId}
          switchTab={switchTab}
          updateProfileImage={updateProfileImage}
          visibleProfilePosts={visibleProfilePosts}
        />
        )}

        {!desktopProfileOverview && (
          <ProfileSection
          {...createProfileSectionBindings({ state: profileState, privacy: privacyState, locale: localeState, blocked: blockedState, sessions: sessionsState, push: pushState, translation: translationState })}
          apiFetch={apiFetch}
          friends={friends}
          onViewFriend={openVisitor}
          onCreateMediaPost={files => { setProfileComposerOpen(true); void addFeedFiles(files); }}
          onCheckIn={() => { setFeedCheckInOpen(true); setProfileComposerOpen(true); }}
          storyBusy={storyBusy || mediaUploading === "story"}
          onCreateStory={() => setStoryDraft({ kind: "choose" })}
          onViewStory={openOwnStory}
          onOpenPost={setActivePostId}
          changeAppLocale={changeAppLocale}
          changeAutoTranslate={changeAutoTranslate}
          changeTargetLanguage={changeTargetLanguage}
          closeProfileTimeline={closeProfileTimeline}
          desktopProfileSettings={desktopProfileSettings}
          fetchAccountSessions={fetchAccountSessions}
          isStandalone={isStandalone}
          loadBlockedUsers={loadBlockedUsers}
          loadProfilePosts={loadProfilePosts}
          logout={logout}
          mediaUploading={mediaUploading}
          messageSoundEnabled={messageSoundEnabled}
          name={name}
          nativeNotifications={nativeNotifications}
          pendingPost={pendingPost}
          postText={postText}
          friendCount={friends.filter(friend => friend.status === "accepted").length}
          profileIdentityForm={profileIdentityForm}
          mobileEditor={mobileEditor}
          settingsView={mobileSettingsView}
          setSettingsView={setMobileSettingsView}
          onProfileQr={() => setQrOpen("mine")}
          onSavedPosts={() => { switchTab("feed"); setFeedFilter("saved"); }}
          profilePrivacyControls={profilePrivacyControls}
          renderPosts={renderPosts}
          revokeAccountSessions={revokeAccountSessions}
          selectedAppLanguage={selectedAppLanguage}
          selectedLanguage={selectedLanguage}
          session={session}
          setDesktopProfileSettings={setDesktopProfileSettings}
          setGlobalSearch={setGlobalSearch}
          setTranslationSettingsSearch={setTranslationSettingsSearch}
          switchTab={switchTab}
          t={t}
          translationSettingsSearch={translationSettingsSearch}
          unblockContact={unblockContact}
          updateProfileImage={updateProfileImage}
          visibleLocaleOptions={visibleLocaleOptions}
          visibleProfilePosts={visibleProfilePosts}
          visibleTranslationSettingsOptions={visibleTranslationSettingsOptions}
        />
        )}
        </>,
        chat: <>
        {tab === 'chat' && desktopSection === null && translationSettingsConversationId === null && (
          <ChatSection
          {...createChatSectionBindings({
            panel: chatPanel,
            runtime: chatRuntime,
            drafts: chatDrafts,
            outbox: chatOutboxState,
            inbox: chatInbox,
            room: chatRoom,
            mutations: chatMutations,
            presentation: chatPresentation,
          })}
          onOpenStoryReply={(story) => openStoryReply(story.id)}
          onContactSaved={(id, metadata) => setContactMetadata(current => ({ ...current, [id]: metadata }))}
          notificationBusyId={notificationBusyId}
          toggleConversationNotifications={toggleConversationNotifications}
          activeChatTranslationSettings={activeChatTranslationSettings}
          activeConversation={activeConversation}
          actOnFriend={actOnFriend}
          addChatFiles={addChatFiles}
          uploadMediaFiles={uploadMediaFiles}
          blockContact={blockContact}
          blockedBusy={blockedBusy}
          changeAutoTranslate={changeAutoTranslate}
          changeTargetLanguage={changeTargetLanguage}
          chatCreateError={chatCreateError}
          chatFriendRelationship={chatFriendRelationship}
          allChatConversations={displayConversations}
          chatListConversations={chatListConversations}
          chatListFilter={chatListFilter}
          chatListQuery={chatListQuery}
          nextChatSearchJumpRevision={nextChatSearchJumpRevision}
          clearActiveConversationHistory={clearActiveConversationHistory}
          copyInviteLink={copyInviteLink}
          createDirect={createDirect}
          createGroupChannel={createGroupChannel}
          refreshGroupChannels={refreshGroupChannels}
          updateChannelAvatar={updateChannelAvatar}
          directUsername={directUsername}
          effectiveAutoTranslate={effectiveAutoTranslate}
          effectiveTargetLanguage={effectiveTargetLanguage}
          friendBusyIds={friendBusyIds}
          friendQuery={friendQuery}
          friendRelationship={friendRelationship}
          friendResults={friendResults}
          friends={friends}
          friendSearchError={friendSearchError}
          friendSearching={friendSearching}
          friendSyncBusy={friendSyncBusy}
          friendSyncError={friendSyncError}
          friendSyncSessionId={friendSyncSessionId}
          groupActivities={groupActivities}
          groupChannelUnreadAvailable={groupChannelUnreadAvailable}
          isProfileDesktop={isProfileDesktop}
          languageOptions={languageOptions}
          languageSearch={languageSearch}
          manuallyTranslated={manuallyTranslated}
          mediaUploading={mediaUploading}
          messageInputRef={messageInputRef}
          chatScrollRefs={{ messagesScrollRef, messageScrollAtBottom, ownSendScrollConversation, pendingMessageScrollRestore }}
          newChatMode={newChatMode}
          openConnectSurface={openConnectSurface}
          onReactionUsers={(message, emoji) => setReactionTarget({kind: "message", id: message.id, initialEmoji: emoji, reactions: message.reactions})}
          onForwardMessage={openMessageForward}
          openVisitor={openVisitor}
          quickSearchControl={quickSearchControl}
          refreshFriendConnections={refreshFriendConnections}
          searchInConversationList={searchInConversationList}
          mobileHeaderSearch={mobileChatHeader ? { onSurfaceChange: setMobileChatSurface, channelQuery: mobileChannelQuery, registerActions: registerMobileChatHeaderActions } : undefined}
          selectGroupChannel={selectGroupChannel}
          setActiveConversationId={selectRoutedConversation}
          setChatCreateError={setChatCreateError}
          setChatListFilter={setChatListFilter}
          setChatListQuery={setChatListQuery}
          setChatSearchJump={setChatSearchJump}
          setDirectUsername={setDirectUsername}
          setFriendQuery={setFriendQuery}
          setFriendResults={setFriendResults}
          setFriendSearchRetry={setFriendSearchRetry}
          setLanguageSearch={setLanguageSearch}
          setManuallyTranslated={setManuallyTranslated}
          setMessageAttachments={setMessageAttachments}
          setNewChatMode={setNewChatMode}
          setQrOpen={setQrOpen}
          setQuickSearchOpen={setQuickSearchOpen}
          setTranslationMenuOpen={setTranslationMenuOpen}
          setTranslationOriginals={setTranslationOriginals}
          setTranslations={setTranslations}
          setTranslationSettingsConversationId={setTranslationSettingsConversationId}
          shareMyProfile={shareMyProfile}
          sortedChatListConversations={sortedChatListConversations}
          switchTab={switchTab}
          t={t}
          translateMessage={translateMessage}
          translationFailures={translationFailures}
          translationMenuOpen={translationMenuOpen}
          translationOriginals={translationOriginals}
          translationPending={translationPending}
          translations={translations}
          unblockContact={unblockContact}
          visibleConversations={visibleConversations}
          visibleLanguageOptions={visibleLanguageOptions}
        />
        )}


        {tab === 'chat' && translationSettingsConversationId !== null &&
          activeConversation?.id === translationSettingsConversationId && (
          <ChatTranslationSection
          activeChatTranslationSettings={activeChatTranslationSettings}
          activeConversation={activeConversation}
          autoTranslate={autoTranslate}
          languageOptions={languageOptions}
          saveConversationTranslationSettings={saveConversationTranslationSettings}
          session={session}
          setNotice={setNotice}
          setTranslationSettingsConversationId={setTranslationSettingsConversationId}
          targetLanguage={targetLanguage}
          translationSettingsConversationId={translationSettingsConversationId}
        />
        )}


        {tab === "chat" && desktopSection === "calls" && (
          <CallsSection
          apiFetch={apiFetch}
          contactsContent={contactsContent}
          displayConversations={displayConversations}
          mobileSearch={phoneSearchLayout ? { query: mobileQuery, onQuery: setMobileQuery } : undefined}
          friendQuery={friendQuery}
          session={session}
          setActiveConversationId={selectRoutedConversation}
          setContactsScreen={setContactsScreen}
          setDesktopSection={setDesktopSection}
          setFriendQuery={setFriendQuery}
          switchTab={switchTab}
          targetLanguage={targetLanguage}
        />
        )}











        </>,
        beforeFeed: <>
        {activePost && (
          <FeedPostDetail
          activePost={activePost}
          pageMode={tab === "feed" && feedRoutePostId > 0}
          onRepostChanged={refreshAfterRepost}
          onShareToChat={openPostShare}
          onOpenOriginal={openFeedPostDetails}
          apiFetch={apiFetch}
          detailCommentId={detailCommentId ?? undefined}
          closeFeedPostDetails={detailCommentId === null ? closeFeedPostDetails : () => closeFeedCommentDetail(activePost, detailCommentId)}
          commentSortOrder={commentSortOrder}
          friendTaggedNames={friendTaggedNames}
          like={like}
          likePreviews={likePreviews}
          onReactionUsers={(post, portalContainer) => setReactionTarget({kind: "post", id: post.id, reactions: post.reactions, portalContainer})}
          name={name}
          openEditPost={openEditPost}
          openVisitor={openPostDetailProfile}
          postDiscussion={renderPostDiscussion(activePost, openPostDetailProfile, true, undefined, undefined, focusedCommentRootId(activePost.id), detailCommentId ?? undefined)}
          profileMedia={profileMedia}
          removeFeedPost={removeFeedPost}
          session={session}
          setCommentSortOrder={setCommentSortOrder}
          setNotice={setNotice}
          syncFeedPost={syncFeedPost}
          targetLanguage={targetLanguage}
          translationPreferencesLoaded={translationPreferencesLoaded}
        />
        )}

        </>,
        feed: (<>{feedRoutePostId > 0 && !activePost ? <div className="flex min-h-0 flex-1 flex-col items-center justify-center gap-3 p-6"><button type="button" onClick={closeFeedPostDetails} className="rounded-lg border border-border px-4 py-2">{uiBundle["copy.common.close"]}</button></div> : null}<FeedSection
          {...createFeedSectionBindings({ ui: feedUi, data: feedData, mutations: feedMutations })}
          hidden={feedRoutePostId > 0}
          actOnFriend={actOnFriend}
          conversationLoadingMore={conversationLoadingMore}
          conversations={phoneSearchLayout && feedCommunitiesOpen && mobileQuery.trim() ? conversations.filter(item => item.name.toLocaleLowerCase('vi-VN').includes(mobileQuery.trim().toLocaleLowerCase('vi-VN'))) : conversations}
          onScrollPosition={rememberFeedScroll}
          friendBusyIds={friendBusyIds}
          friendRequests={friendRequests}
          friends={friends}
          hasMoreConversations={hasMoreConversations}
          isProfileDesktop={isProfileDesktop}
          loadMoreConversations={loadMoreConversations}
          mediaUploading={mediaUploading}
          name={name}
          normalizedSearch={normalizedSearch}
          onSearchSubmit={query => navigate(ROUTE.search + '?q=' + encodeURIComponent(query))}
          communityCard={<CommunitySuggestions
            title={uiBundle["copy.feed.yourCommunities"]}
            joinedItems={conversations.filter(group => group.type === "group").slice(0, 3).map(group => ({
              id: group.id, name: group.name, memberCount: group.memberCount,
              avatarUrl: group.avatarUrl,
            }))}
            onViewAll={() => switchTab("discover")}
            onOpenJoined={(id) => {
              switchTab("chat");
              setChatListFilter("all");
              selectRoutedConversation(id);
            }}
          />}
          openVisitor={openVisitor}
          profileMedia={profileMedia}
          renderPosts={renderPosts}
          searchedPosts={searchedPosts}
          setActiveConversationId={selectRoutedConversation}
          setChatListFilter={setChatListFilter}
          setStoryDraft={setStoryDraft}
          pendingStory={pendingStoryView}
          retryStory={retryStory}
          cancelStory={cancelStory}
          switchTab={switchTab}
        /></>),
        afterFeed: <>


        <ChatActionDialogs
          conversation={{
            id: conversationActionId,
            candidates: [displayConversations, conversationListSearch.items, conversationCategories.items],
            conversationMenuPosition, pinBusy, setConversationActionId, toggleConversationPin,
            onSetUnread: setConversationUnread,
            notificationBusy: notificationBusyId !== null,
            onToggleNotifications: toggleConversationNotifications,
            historyActionBusy, clearSelectedConversationHistory,
            categories: conversationCategories.categories,
            categoryBusy: conversationCategories.busy,
            onAssignCategory: conversationCategories.assign,
          }}
          group={{
            groupId: activeConversation?.type === "group" ? activeConversation.id : null,
            viewedId: groupActivityViewedId,
            kind: groupActivityCreateKind,
            activity: viewedGroupActivity,
            onClose: () => { setGroupActivityCreateKind(null); setGroupActivityViewedId(null); },
            onCreate: groupActivities.create,
            onVote: groupActivities.vote,
            onTogglePin: groupActivities.setPin,
          }}
          message={{
            id: messageActionId, messages, onForwardMessage: openMessageForward, copyMessageContent,
            editOwnMessage, messageActionMode, messageCopyTarget, pinnedMessages, recallOwnMessage,
            session, setMessageActionId, setReplyingTo, toggleMessagePin, toggleReaction, translateMessage,
          }}
        />

        {activeStoryId !== null && !activeStory && (
          <StoryRouteStatus state={viewerLoadState} onClose={() => setActiveStoryId(null)} onRetry={retryViewer} />
        )}
        <StoryOverlay
          key={session.sessionId}
          request={apiFetch}
          activeStory={activeStory}
          deleteStory={deleteStory}
          name={name}
          openVisitor={openVisitor}
          openMessages={() => switchTab("chat")}
          replyToStory={replyToStory}
          reportStory={reportStory}
          setActiveStoryId={setActiveStoryId}
          shareStory={shareStory}
          stories={viewerStories}
          storyBusy={storyBusy}
        />

        </>,
      }}
    >

      {storyDraft && (tab === "feed" || tab === "profile") && (
          <StoryDraftOverlay
          createStory={createStory}
          mediaUploading={mediaUploading}
          setStoryDraft={setStoryDraft}
          storyBusy={storyBusy}
          storyDraft={storyDraft}
          draftKey={String(session.user.id)}
        />
        )}
      <AppComposerOverlays
        tab={tab}
        feedComposerOpen={feedComposerOpen}
        profileComposerOpen={profileComposerOpen}
        profileTimelineOpen={profileTimelineOpen}
        desktopProfileOverview={desktopProfileOverview}
        editingPost={editingPost}
        mediaUploading={mediaUploading}
        pendingPost={pendingPost}
        postComposer={postComposer}
        postEditBusy={postEditBusy}
        restoreDraftAfterEdit={restoreDraftAfterEdit}
        setFeedCheckInOpen={setFeedCheckInOpen}
        setFeedComposerOpen={setFeedComposerOpen}
        setProfileComposerOpen={setProfileComposerOpen}
      />
      <ChatShareDialogs
        target={shareTarget}
        conversations={conversations}
        hasMore={hasMoreConversations}
        loadingMore={conversationLoadingMore}
        loadMore={loadMoreConversations}
        uploadFiles={uploadMediaFiles}
        onDismiss={dismissShareTarget}
        onOpenConversation={(id) => { switchTab("chat"); selectRoutedConversation(id); }}
        onPostSent={(destinationName) => setNotice(`Đã gửi bài viết đến ${destinationName}.`, "success")}
      />
      {reactionTarget && (
        <ReactionParticipantsDialog
          key={`${session.sessionId}:${reactionTarget.kind}:${reactionTarget.id}`}
          kind={reactionTarget.kind}
          id={reactionTarget.id}
          initialEmoji={reactionTarget.initialEmoji}
          portalContainer={reactionTarget.portalContainer}
          reactions={reactionTarget.reactions}
          request={apiFetch}
          onClose={() => setReactionTarget(null)}
        />
      )}

      <GroupInviteJoinDialog
        request={apiFetch}
        notify={(message) => setNotice(message)}
        onJoined={async (id) => {
          await refreshConversations();
          setTab("chat");
          selectRoutedConversation(id);
        }}
      />

      <AppShellCallManager
        request={apiFetch}
        apiBase={API}
        token={session.token}
        sessionId={session.sessionId}
        userId={session.user.id}
        sourceLanguage={effectiveAppLocale}
        targetLanguage={targetLanguage}
        conversations={displayConversations}
      />

      <BottomNavigation
        tab={tab}
        t={t}
        switchTab={(nextTab) => {
          switchTab(nextTab);
          if (nextTab === "profile") setProfileTimelineOpen(true);
        }}
        unreadTotal={unreadTotal}
        username={session.user.username}
        displayName={
          profileMedia?.displayName ||
          session.user.displayName ||
          session.user.username
        }
      />
    </AppLayout>
    <PostMediaViewer key={session.sessionId} />
    </UiLocaleContext.Provider>
  );
}