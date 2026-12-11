import TravelPageSlot from '../features/profile/components/TravelPageSlot';
import { createFeedPagePresentation } from "./layouts/createFeedPagePresentation";
import { ProfilePageSurface } from "../features/profile/components/createProfilePagePresentation";
import { createChatSurfacePresentation } from "../features/chat/components/createChatSurfacePresentation";
import { UiLocaleContext } from "../shared/i18n/locale";
import { SessionResponseCache } from "../shared/lib/sessionCache";
import { useChatMessageRuntime } from "../features/chat/hooks/useChatMessageRuntime";
import { useActiveChatPresentation } from "../features/chat/hooks/useActiveChatPresentation";
import "../features/chat/styles/chat-pins.css";
import { useSession } from "../shared/context/SessionContext";
import { useApi } from "../shared/context/ApiContext";
import { useNotice } from "../shared/context/NoticeContext";
import { useAppRuntimeLifecycle } from "./hooks/useAppRuntimeLifecycle";
import { createAppLogout } from "./lifecycle/createAppLogout";
import { createAppTabSwitch } from "./navigation/createAppTabSwitch";
import { useFeedRouteLifecycle } from "./navigation/useFeedRouteLifecycle";
import { useFeedPostSurface } from "../features/feed/hooks/useFeedPostSurface";
import { useAppChatSearchState } from "./hooks/useAppChatSearchState";
import { useAppInstallState } from "./hooks/useAppInstallState";
import { useLatest } from "../shared/hooks/useLatest";
import { useChatOutboxReconnect } from "./hooks/useChatOutboxReconnect";
import { useDesktopShortcuts } from "./hooks/useDesktopShortcuts";
import { useChatInboxRuntime } from "../features/chat/hooks/useChatInboxRuntime";
import { revokeConversationMembership } from "../features/chat/lib/conversationMembershipLifecycle";
import { useChatRoomRuntime } from "../features/chat/hooks/useChatRoomRuntime";
import { useContactData,useContactSurfaceLifecycle } from "../features/contacts/hooks/useContactData";
import { createContactPresentation } from "../features/contacts/utils/contactPresentation";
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
import { useDesktopSectionState } from "./navigation/useDesktopSectionState";
import { useAppMutationLocks } from "./hooks/useAppMutationLocks";
import { useAppConnectionStatus } from "./hooks/useAppConnectionStatus";
import { useProfileQrSurface } from "../features/profile/hooks/useProfileQrSurface";
import { createVisitorNavigation } from "./navigation/createVisitorNavigation";
import { useMessageSoundPreference } from "./hooks/useMessageSoundPreference";
import { useChatConversationRoute } from "./router/useChatConversationRoute";
import { useChatRouteConversation } from "../features/chat/hooks/useChatRouteConversation";
import type { InstallPromptEvent } from "../features/pwa/types";
import {
type ToastKind,
} from "../shared/utils/toast";
import { createPostComposerPresenter as PostComposerPresenter } from "../features/feed/components/createPostComposerPresenter";
import { createPostComposerBindings } from "../features/feed/components/createPostComposerBindings";
import { useReactionParticipantsSurface } from "./layouts/useReactionParticipantsSurface";
import { useGroupActivities } from "../features/chat/components/GroupActivities";
import { createProfileSettingsPresentation } from "../features/profile/components/createProfileSettingsPresentation";
import BottomNavigation from "./navigation/BottomNavigation";
import AppSidebar from "./navigation/AppSidebar";
import { createShellNavigationBindings } from "./navigation/createShellNavigationBindings";
import { useDesktopScreenshot } from "./navigation/useDesktopScreenshot";
import { useNotificationPresentation } from "../features/notifications/hooks/useNotificationPresentation";
import "../features/chat/styles/community-groups.css";
import { createChatOverlayPresentation } from "./layouts/createChatOverlayPresentation";
import ContactsView from "../features/contacts/components/ContactsView";
import { createContactsViewBindings } from "../features/contacts/components/createContactsViewBindings";
import {
type Dispatch,
type MutableRefObject,
type SetStateAction,
useCallback,
useMemo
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

import { createShellHeaderPresentation } from "./header/createShellHeaderPresentation";
import AppLayout from "./layouts/AppLayout";
import AppShellOverlays from "./layouts/AppShellOverlays";
import { withContactNicknames, selectConversationRail } from "../features/chat/lib/conversationRailSelectors";
import { createSecondaryPageSlots } from "./router/createSecondaryPageSlots";
import AppShellNotices from "./layouts/AppShellNotices";
import AppShellCallManager from "./layouts/AppShellCallManager";

import { useAuthedDeepLinks } from "./navigation/useAuthedDeepLinks";
import AppQuickSearch from "./header/AppQuickSearch";
import { createMobileSearchPresentation } from "./header/createMobileSearchPresentation";
import CallsSection from "../features/calls/components/CallsSection";
import { createStoryOverlayPresentation } from "../features/feed/components/createStoryOverlayPresentation";
import { useStoryViewerSurface } from "../features/feed/hooks/useStoryViewerSurface";
import { useProfileSurfaceUi } from "../features/profile/hooks/useProfileSurfaceUi";
import ChatActionDialogs from "../features/chat/components/ChatActionDialogs";
import { useMobileHeaderSearch } from "./header/useMobileHeaderSearch";
import AppComposerOverlays from "./layouts/AppComposerOverlays";
import { useNearbyDiscovery } from "../features/discover/hooks/useNearbyDiscovery";
import { useAccountSessions } from "../features/auth/hooks/useAccountSessions";
import { usePushController } from "../features/notifications/hooks/usePushController";
import { useMessageClipboard } from "../features/chat/hooks/useMessageClipboard";
import { useMediaUploadController,useMediaUploads } from "../features/chat/hooks/useMediaUploads";
import { useContactActions } from "../features/contacts/hooks/useContactActions";
import { useTranslationActions } from "../features/chat/hooks/useTranslationActions";
import { useChatMutationRuntime } from "../features/chat/hooks/useChatMutationRuntime";
import { useConversationCommandRuntime } from "../features/chat/hooks/useConversationCommandRuntime";
import { useGroupChannelLiveSync } from "../features/chat/hooks/useGroupChannelLiveSync";
import { useChatCreation } from "../features/chat/hooks/useChatCreation";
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
import { useChatTranslationSettingsUi } from "../features/chat/hooks/useChatTranslationSettingsUi";
import { useProfileState,useProfileSurfaceLifecycle } from "../features/profile/hooks/useProfileState";
import { createProfileEditorPresentation } from "../features/profile/hooks/createProfileEditorPresentation";
import { useProfileIdentityActions } from "../features/profile/hooks/useProfileIdentityActions";
import { useFeedUiState } from "../features/feed/hooks/useFeedUiState";
import { useChatPanelState } from "../features/chat/hooks/useChatPanelState";
import { useGroupWorkspaceState } from "../features/chat/hooks/useGroupWorkspaceState";
import { useChatDraftState } from "../features/chat/hooks/useChatDraftState";
import { useConversationViewReset } from "../features/chat/hooks/useConversationViewReset";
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
  const groupWorkspace = useGroupWorkspaceState({});
  const { chatCreateError, newChatMode, setChatCreateError, setNewChatMode, setQuickCreateOpen } = groupWorkspace;

  const routes = useAppRouteNavigation(saveSession);
  const profileState = useProfileState({ sessionId: session.sessionId, ownProfileRoute: routes.ownProfileRoute });
  const {
    isProfileDesktop, profileComposerOpen, profileEditorOpen, profileMedia, profilePosts,
    profileTimelineOpen, setProfileComposerOpen, setProfileEditorOpen,
    setProfileTimelineOpen,
  } = profileState;

  const localeState = useAppLocaleState({  });
  const {
    appLocale, languageSearch, localeSearch, setAppLocale, uiBundle, preferenceRevision,
    translationPreferencesLoaded, setTranslationPreferencesLoaded,
  } = localeState;

  const friendSearch = useFriendSearch({});
  const {
    friendActionBusy, friendBusyIds, friendQuery, friendResults, friendSearchError, friendSearchRetry,
    setFriendQuery, setFriendResults, setFriendSearchError,
    setFriendSearching,
  } = friendSearch;

  const blockedState = useBlockedUsers({ sessionId: session.sessionId });
  const { setBlockedError, setBlockedOpen, setBlockedUsers } = blockedState;

  const nearbyState = useNearbyState({});
  const { nearbyBusy, nearbyRadiusKm, nearbyRequest, nearbyResultRadiusKm, nearbyScanning, nearbyUntil, nearbyUsers, setNearbyBusy, setNearbyRadiusKm, setNearbyResultRadiusKm, setNearbyScanning, setNearbyUntil, setNearbyUsers } = nearbyState;

  const sessionsState = useSessionsPanel({ session });
  const {
    managedSessions, sessionsBusy, setManagedSessions, setSessionsBusy, setSessionsError, setSessionsOpen,
  } = sessionsState;

  const routeLocation = useLocation();
  const isSearchResultsRoute = routeLocation.pathname === "/search";
  const navigate = useNavigate();
  useGlobalSearchShortcut();
  const { tab, setTab, contactsScreen, setContactsScreen, desktopProfileSettings, setDesktopProfileSettings, visitorUsername, openVisitorProfile, closeVisitor } = routes;
  const feedUi = useFeedUiState({ tab, sessionId: session.sessionId });
  const {
    likePreviews, pendingComments, pendingPost, activePostId, activeStoryId, isStoryReply, openStoryReply,
    commentEditors, commentSortOrder, feedCommunitiesOpen, feedComposerOpen, feedFilter, feedViewRef,
    searchHasScrolled, setActivePostId, setActiveStoryId, setCommentEditors, setCommentSortOrder,
    setFeedCheckInOpen, setFeedCommunitiesOpen, setFeedComposerOpen, setFeedFilter, setSearchHasScrolled,
    setStoryBusy, setStoryDraft: setStoryDraftState, storyBusy, storyDraft: storedStoryDraft,
  } = feedUi;

  const storyCreation = useStoryCreationRoute(storedStoryDraft, setStoryDraftState);
  const { setStoryDraft } = storyCreation;

  const tabRef = useLatest(tab);
  const chatSearch = useAppChatSearchState();
  const {
    globalSearch, setGlobalSearch, chatListQuery: desktopChatListQuery, setChatListQuery: setDesktopChatListQuery,
    chatListFilter, setChatListFilter,
    quickSearchOpen, setQuickSearchOpen, phoneSearchLayout, quickSearchAnchorRef,
    chatSearchJump, setChatSearchJump,
    nextChatSearchJumpRevision, lastScrolledSearchJump,
  } = chatSearch;
  const chatPanel = useChatPanelState({ sessionId: session.sessionId, chatVisible: tab === 'chat' });
  const {
    activeConversationId, setActiveConversationId, activeConversationIdRef, selectedChannelId, activeChannelIdRef,
    openPostShare, openMessageForward, conversationActionId,
    conversationMenuPosition, groupActivityCreateKind, groupActivityViewedId, historyActionBusy,
    messageActionId, messageActionMode, replyingTo, setChannelSelection, setConversationActionId,
    setGroupActivityCreateKind, setGroupActivityViewedId, setGroupChannelState, setGroupMemberViewOpen, setMessageActionId, setReplyingTo, setSharedContentOpen,
  } = chatPanel;
  const selectRoutedConversation = useChatConversationRoute(activeConversationId, setActiveConversationId);
  const chatRuntime = useChatMessageRuntime();
  const {
    messagesScrollRef, messageScrollAtBottom, ownSendScrollConversation, messageCopyTarget, messageSending,
    sendingRef, reactionPreviews, setReactionPreviews, messageChanges, resetMessageChanges,
    pendingSend,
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
  const reactionParticipants = useReactionParticipantsSurface(session.sessionId, apiFetch);
  const actionLocks = useAppMutationLocks();
  const chatOutboxState = useChatOutboxState({ session, sessionRef, actionLocksRef: actionLocks, setNotice });
  const {
    chatOutboxRef, chatOutboxSession, sendingClientIDs, retryOutboxBusy, setChatOnline,
    updateChatOutbox,
  } = chatOutboxState;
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
  const qrSurface = useProfileQrSurface(session.user, openVisitor);
  const { setQrOpen } = qrSurface;
  const { desktopSection, setDesktopSection } = useDesktopSectionState(routeLocation.pathname);
  const { translationSettingsConversationId, setTranslationSettingsConversationId, translationSettingsSearch, setTranslationSettingsSearch } = useChatTranslationSettingsUi(session.user.id, activeConversationId);
  const profileSurface = useProfileSurfaceUi({
    state: profileState, tab, sessionId: session.sessionId, desktopProfileSettings,
  });
  const { desktopProfileOverview, mobileSettingsScope, mobileSettingsView, setMobileSettingsView } = profileSurface;
  const mobileSearch = useMobileHeaderSearch({
    sessionId: session.sessionId, routeLocation, tab, phoneSearchLayout, desktopSection,
    activeConversationId, selectedChannelId, feedFilter, feedCommunitiesOpen, chatListFilter, profileTimelineOpen,
    mobileSettingsView, translationSettingsConversationId, desktopChatListQuery, setDesktopChatListQuery, activePostId, globalSearch,
  });
  const { mobileQuery, setMobileQuery, mobileChannelQuery, registerMobileChatHeaderActions, chatListQuery, setChatListQuery, feedQuery, setMobileChatSurface } = mobileSearch;
  useProfileSurfaceLifecycle(tab === "profile" && (profileTimelineOpen || desktopProfileOverview), setProfileComposerOpen, setProfileEditorOpen);
  const { mentions: postMentions, readPostMention, manageNotification, isCurrentVisit: isCurrentMentionVisit } = usePostMentions({
    sessionId: session.sessionId,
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
  const mediaController = useMediaUploadController({ apiFetch, session, sessionRef });
  const { mediaUploading, mediaUploadProgress, mediaUploadAbort, uploadMediaFiles, resetMediaUpload } = mediaController;
  const translationState = useTranslationState({ session, activeConversationId });
  const {
    effectiveTargetLanguage, autoTranslate,
    conversationTranslationOverrides, setAutoTranslate,
    setTargetLanguage, setTranslationOriginals, setTranslations, targetLanguage,
    translationOriginals,
    translations,
  } = translationState;
  const { setStatus } = useAppConnectionStatus();
  const isStandalone = useAppInstallState(() => {
    setInstallPrompt(null);
    setNotice("Sovo đã được cài vào thiết bị");
  });
  const sound = useMessageSoundPreference();
  const { messageSoundEnabled, setMessageSoundEnabled, messageSoundEnabledRef, messageSound } = sound;
  const { messageInputRef } = useChatComposerSurface({ tab, activeConversationId, desktopSection, messageText });

  useDesktopShortcuts({
    sessionRef,
    onOpenChat: () => setTab("chat"),
    messageInputRef,
  });

  const privacyState = usePrivacySettings({ apiFetch, session, setNotice, locale: resolveEffectiveLocale(appLocale, isAppLocale), bundle: uiBundle });
  const { privacy } = privacyState;

  const chatInbox = useChatInboxRuntime({
    session, sessionRef, apiFetch, setStatus, setNotice,
    activeConversationIdRef, setMessageDrafts, purgeConversation,
  });
  const {
    conversations, setConversations, revokedConversationIds, membershipSnapshot,
    membershipEventSequence,
    refreshConversations, setConversationUnread, conversationCategories,
  } = chatInbox;

  const contactData = useContactData({
    session,
    sessionRef,
    apiFetch,
    setStatus,
    setNotice,
  });
  const {
    friends, friendRequests, contactMetadata, setContactMetadata,
    clearFriendConnections, refreshFriendConnections,
  } = contactData;
  const { contactSearchResults, friendRelationship } = createContactPresentation(contactData, friendSearch);

  const feedData = useFeedDataRuntime({
    session, sessionRef, apiFetch, setStatus, setNotice, actionLocks, setActivePostId,
    tab, routeLocation, feedQuery, feedFilter, searchHasScrolled, setTab,
  });
  const {
    posts, setPosts, savedPosts, stories, storyLoadState, setStories, refreshPosts, refreshStories, detailCommentId,
    routedPost, followingFeed, feedSearchActive, postSearch,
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
    pendingMessageScrollRestore, setGroupSettingsOpen, setGroupMembers, pinnedMessages,
    pinBusy, toggleMessagePin, toggleConversationPin,
    conversationListSearch, conversationSearching, chatQuickSearch,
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
    sessionId: session.sessionId,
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
  const feedPostSurface = useFeedPostSurface({
    posts, profilePosts, likePreviews, tab, pathname: routeLocation.pathname, search: routeLocation.search,
    activePostId, detailCommentId, routedPost, savedPosts, searchPosts: postSearch.posts, followingPosts: followingFeed.posts,
  });
  const { visiblePosts, visibleProfilePosts, feedRoutePostId } = feedPostSurface;

  const storyViewer = useStoryViewerSurface({
    sessionId: session.sessionId, isStoryReply, activeStoryId, request: apiFetch, stories, storyLoadState, refreshStories,
  });
  const languagePresentation = useLanguagePresentation({
    appLocale, targetLanguage, languageSearch, localeSearch, translationSettingsSearch, uiBundle,
  });
  const { effectiveAppLocale, t, uiLocaleContext } = languagePresentation;

  const inviteSharing = useInviteSharing({ setActiveConversationId, setFriendQuery, setNewChatMode, setQuickCreateOpen, setTab });
  const { connectUrl, openConnectSurface } = inviteSharing;

  const feedMutations = useFeedMutationRuntime({
    data: feedData, ui: feedUi, profile: profileState, actionLocks, friends, mediaUploading, name,
    tab, desktopProfileOverview, sessionId: session.sessionId, visiblePosts, visibleProfilePosts,
  });
  const {
    removeFeedPost, syncFeedPost, loadProfilePosts, editingPost, openEditPost, postAttachments, postEditBusy,
    postText, restoreDraftAfterEdit, setPostAttachments, like, addComment, manageFeedComment, reportFeedComment,
    setCommentLike, replaceFeedPostDetails,
    openFeedCommentDetail, openFeedCommentThread, openFeedPostDetails,
  } = feedMutations;

  const chatCommands = useConversationCommandRuntime({
    inbox: chatInbox, room: chatRoom, panel: chatPanel, responseCache, setTranslations, activeConversation,
    messageScrollAtBottomRef: messageScrollAtBottom, setChatSearchJump, apiFetch, setNotice,
    closeClearedRoute: id => { if (routeConversationId === id) navigate(TAB_PATH.chat, { replace: true }); },
  });
  const { clearSelectedConversationHistory, notificationBusyId, toggleConversationNotifications } = chatCommands;
  const chatCreation = useChatCreation({
    inbox: chatInbox, workspace: groupWorkspace, actionLocks, setActiveConversationId: selectRoutedConversation,
    setDesktopSection, setFriendQuery, setFriendResults, setGlobalSearch, setTab, setTranslations,
  });
  const { openDirectByUsername, createGroup } = chatCreation;

  const translationActions = useTranslationActions({
    ...translationState, ...localeState, activeConversationId, activeConversationIdRef,
    apiFetch, session, sessionRef, setNotice, setTranslationSettingsSearch,
  });
  const { saveConversationTranslationSettings, translateMessage } = translationActions;

  const mediaActions = useMediaUploads({ activeConversationId, channelDraftKey, mediaUploadAbort, mediaUploading, messageAttachments, messageSending, pendingPost, postAttachments, selectedChannelId, session, sessionRef, setChannelDrafts, uploadMediaFiles, setMessageDrafts, setNotice, setPostAttachments });
  const { addFeedFiles } = mediaActions;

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
    ...profileState, session, sessionRef, apiFetch, saveSession: routes.saveProfileSession, setNotice, uploadMediaFiles,
    onLoadError: () => setStatus("Đang kết nối lại..."),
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

  function logout(revoke = true, clearStorage = true) {
    createAppLogout({
      chatInbox, chatRoom, chatPanel, chatRuntime, chatDrafts, chatOutbox: chatOutboxState,
      feedData, feedUi, feedMutations, profile: profileState, nearby: nearbyState,
      contacts: contactData, friendSearch, translation: translationState, locale: localeState,
      actionLocks, pendingRequests, mutationRequests, messageSound, resetMediaUpload,
      setFriendPreview, visitorUsername, navigate, sessionRef, endSession, setNotice,
    })(revoke, clearStorage);
  }
  const { fetchAccountSessions, revokeAccountSessions } = useAccountSessions({ logout, managedSessions, sessionRef, sessionsBusy, setManagedSessions, setNotice, setSessionsBusy, setSessionsError, setSessionsOpen });

  const nativeNotifications = useAppRuntimeLifecycle({
    session, sessionRef, sessionClient, apiFetch, setStatus, responseCache, purgeConversation, tabRef,
    inbox: chatInbox, feed: feedData, contacts: contactData, panel: chatPanel, room: chatRoom,
    runtime: chatRuntime, drafts: chatDrafts, outbox: chatOutboxState, translation: translationState,
    activeConversationTypeRef, translationPreferencesLoaded, translateMessage, sound,
    tab, pathname: routeLocation.pathname, feedViewRef,
    switchTab: next => switchTab(next), selectConversation: selectRoutedConversation,
    onNotificationError: message => setNotice(message, "warning"),
    expireSession: () => {
      logout(false);
      setNotice("Phiên đăng nhập đã bị thu hồi. Vui lòng đăng nhập lại.", "warning");
    },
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
  const storyActions = useStoryActions({ refreshStories, mediaUploading, name, retryQueuedChatMessages, setActiveStoryId, setChatOnline, setStories, setStoryBusy, setStoryDraft, storyBusy, updateChatOutbox, uploadMediaFiles });
  const { pendingStory } = storyActions;
  const pendingStoryView = selectPendingStoryView(pendingStory, mediaUploading, mediaUploadProgress);
  const openOwnStory = createOpenOwnStory(stories, name, setActiveStoryId);

  const contactActions = useContactActions({
    ...contactData, ...friendSearch, ...blockedState,
    apiFetch, conversations, friendRelationship, openDirectByUsername, refreshConversations, session, sessionRef,
    setActiveConversationId: selectRoutedConversation, setConversations, setDesktopSection, setFriendPreview, setNotice, setTab,
  });
  const { actOnFriend, blockContact, declineFriendRequest, loadBlockedUsers, removeAcceptedFriend, unblockContact } = contactActions;

  useChatOutboxReconnect({
    sessionId: session.sessionId,
    retryQueuedMessages: retryQueuedChatMessages,
    setChatOnline,
  });

  useChatOutboxReceiptReconciliation({
    messages,
    sessionId: session.sessionId,
    userId: session?.user.id ?? null,
    chatOutboxRef,
    updateChatOutbox,
  });

  const unreadTotal = nativeNotifications.unreadCount ?? 0;
  const { notificationConversations, notificationItemCount, notificationBadgeText } = useNotificationPresentation({
    sessionId: session.sessionId, request: apiFetch, conversations, active: tab === "notifications", friendRequests, postMentions,
  });
  const conversationRail = selectConversationRail({
    displayConversations, category: conversationCategories, revokedIds: revokedConversationIds.current,
    membershipIds: membershipSnapshot.current, search: conversationListSearch, query: chatListQuery, filter: chatListFilter, contactMetadata,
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

  const profileEditor = createProfileEditorPresentation({
    state: profileState, name, sessionDisplayName: session.user.displayName, hasEmail: Boolean(session.user.email),
    mediaUploading, saveProfileIdentity, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, navigateTab,
  });
  const { switchTab } = profileEditor;

  const profileSettings = createProfileSettingsPresentation({
    state: profileState, privacy: privacyState, saveProfileIdentity, t,
  });
  const postComposer = <PostComposerPresenter {...createPostComposerBindings({
    ui: feedUi, draft: feedMutations, name, friends,
    media: { addFeedFiles, mediaUploading, uploadProgress: mediaUploadProgress },
    profileDisplayName: profileMedia?.displayName, sessionDisplayName: session.user.displayName,
    profileComposerOpen, cancelUpload: () => mediaUploadAbort.current?.abort(),
  })} />;

  const feedPresentation = createFeedSurfacePresentation({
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
    onReactionUsers: reactionParticipants.openPost,
    refreshPosts, refreshFollowing: followingFeed.refresh, retrySearch: postSearch.retry, loadProfilePosts, tab, feedFilter, feedSearchActive,
  });
  const { refreshAfterRepost, renderPosts } = feedPresentation;
  const feedPage = createFeedPagePresentation({
    bindings: { ui: feedUi, data: feedData, mutations: feedMutations },
    surface: feedPostSurface, presentation: feedPresentation,
    inbox: chatInbox, contacts: contactData, search: friendSearch, profile: profileState, story: storyActions,
    tab, detailCommentId, feedQuery, phoneSearchLayout, mobileQuery,
    communityTitle: uiBundle["copy.feed.yourCommunities"], closeLabel: uiBundle["copy.common.close"],
    view: { actOnFriend, onScrollPosition: rememberFeedScroll, mediaUploading, name, onSearchSubmit: query => navigate(ROUTE.search + "?q=" + encodeURIComponent(query)), openVisitor, setActiveConversationId: selectRoutedConversation, setChatListFilter, setStoryDraft, pendingStory: pendingStoryView, switchTab },
    detail: { apiFetch, friendTaggedNames, onReactionUsers: reactionParticipants.openPost, onShareToChat: openPostShare, session, setNotice, targetLanguage, translationPreferencesLoaded },
  });

  const profilePage = <ProfilePageSurface {...{
    owners: { state: profileState, privacy: privacyState, locale: localeState, blocked: blockedState, sessions: sessionsState, push: pushState, translation: translationState },
    surface: profileSurface, editor: profileEditor, settings: profileSettings,
    identity: { saveProfileIdentity, updateProfileImage },
    common: { apiFetch, friends, loadProfilePosts, mediaUploading, name, openVisitor, pendingPost, renderPosts, session, setActivePostId, visibleProfilePosts },
    feed: { postText, storyBusy, setStoryDraft, setFeedCheckInOpen, setFeedFilter, setPosts }, media: mediaActions,
    onViewStory: openOwnStory, onProfileQr: () => setQrOpen("mine"),
    mobile: { desktopProfileSettings, fetchAccountSessions, isStandalone, loadBlockedUsers, logout, messageSoundEnabled, nativeNotifications, revokeAccountSessions, setDesktopProfileSettings, setGlobalSearch, setTranslationSettingsSearch, translationSettingsSearch, unblockContact },
    translationActions, language: languagePresentation,
    visitorUsername, translationPreferencesLoaded,
    visitor: {
      relationship: friendRelationship, friendBusy: friendActionBusy, onFriend: actOnFriend,
      onRemoveFriend: friend => removeAcceptedFriend(friend, { keepProfileOpen: true }),
      onMessage: async username => { await openDirectByUsername(username); },
      onReactionUsers: reactionParticipants.openPost, onOpenOriginal: openFeedPostDetails, onRepostChanged: refreshAfterRepost,
      onShareToChat: openPostShare, onUpdated: syncFeedPost, onEditPost: openEditPost, taggedNames: friendTaggedNames, updates: posts, onDeleted: removeFeedPost, feedback: setNotice,
    },
  }} />;

  const contactsContent = <ContactsView {...createContactsViewBindings({
    data: contactData, search: friendSearch, actions: contactActions, sessionId: session.sessionId,
    contactSearchResults, friendRelationship, screen: contactsScreen, onScreenChange: setContactsScreen,
    mobileSearch: phoneSearchLayout && (tab === 'contacts' || (desktopSection === 'calls' && routeLocation.pathname === '/calls/directory')) ? { query: mobileQuery, onQuery: setMobileQuery } : undefined,
    openDirectByUsername, setFriendPreview, connectionUrl: connectUrl(),
    onSettings: () => navigate("/settings/privacy"), onScanQr: () => setQrOpen("scan"),
    embeddedInCalls: tab === "chat" && desktopSection === "calls",
    callConversations: displayConversations,
    onOpenCallChat: id => { setDesktopSection(null); selectRoutedConversation(id); },
  })} />;

  const { searchInConversationList, mobileChatHeader, mobile: headerSearch, onMobileOpen } = createMobileSearchPresentation({
    search: mobileSearch, phoneSearchLayout, tab, desktopSection, translationSettingsConversationId,
    activeConversation, pathname: routeLocation.pathname, feedRoutePostId,
  });
  const quickSearchControl = (
    <AppQuickSearch
      tab={tab}
      mobile={headerSearch}
      onMobileOpen={onMobileOpen}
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

  const chatSurface = createChatSurfacePresentation({
    bindings: { panel: chatPanel, runtime: chatRuntime, drafts: chatDrafts, outbox: chatOutboxState, inbox: chatInbox, room: chatRoom, mutations: chatMutations, presentation: chatPresentation },
    tab, desktopSection, translationSettingsConversationId,
    commands: chatCommands, translation: translationState, translationActions, workspace: groupWorkspace,
    contactActions, contactData, friendSearch, blocked: blockedState, search: chatSearch, mobileSearch,
    locale: localeState, language: languagePresentation, media: mediaController, mediaActions,
    creation: chatCreation, invite: inviteSharing, profile: profileState, rail: conversationRail,
    translationPage: { autoTranslate, targetLanguage, saveConversationTranslationSettings, session, setNotice },
    view: {
      onOpenStoryReply: story => openStoryReply(story.id),
      onContactSaved: (id, metadata) => setContactMetadata(current => ({ ...current, [id]: metadata })),
      activeConversation, chatFriendRelationship, allChatConversations: displayConversations, friendRelationship,
      groupActivities, groupChannelUnreadAvailable, messageInputRef,
      chatScrollRefs: { messagesScrollRef, messageScrollAtBottom, ownSendScrollConversation, pendingMessageScrollRestore },
      onReactionUsers: reactionParticipants.openMessage, onForwardMessage: openMessageForward, openVisitor,
      quickSearchControl, searchInConversationList,
      mobileHeaderSearch: mobileChatHeader ? { onSurfaceChange: setMobileChatSurface, channelQuery: mobileChannelQuery, registerActions: registerMobileChatHeaderActions } : undefined,
      setActiveConversationId: selectRoutedConversation, setQrOpen, switchTab, setTranslationSettingsConversationId,
    },
  });
  const shellNavigation = createShellNavigationBindings({
    user: session.user, tab, t, unreadTotal, switchTab, desktopSection, feed: feedUi, profile: profileState,
    notificationCount: notificationItemCount, settingsActive: desktopProfileSettings, searchActive: isSearchResultsRoute,
    onSearch: () => navigate(ROUTE.search), onScreenshot: screenshot.captureWithoutWindow, screenshotBusy: screenshot.busy,
    openSettings: () => navigate(ROUTE.settings),
  });
  const shellHeader = createShellHeaderPresentation({
    routes, profile: profileState, feed: feedUi, group: groupWorkspace, chatSearch, mobileSearch, categories: conversationCategories,
    user: session.user, name, desktopSection, activeConversationName: activeConversation?.name, hasActiveConversation: Boolean(activeConversation),
    translationSettingsOpen: translationSettingsConversationId !== null, searchResults: isSearchResultsRoute,
    desktopProfileOverview, mobileSettingsOpen: Boolean(mobileSettingsScope && mobileSettingsView), mobileChatHeader, quickSearch: quickSearchControl,
    notifications: { notificationCount: notificationItemCount, notificationBadgeText },
    switchTab, setFriendQuery, scanQr: () => setQrOpen("scan"), openConnect: () => openConnectSurface(),
  });
  const chatOverlays = createChatOverlayPresentation({
    panel: chatPanel, inbox: chatInbox, switchTab, setTab, selectConversation: selectRoutedConversation,
    request: apiFetch, notify: setNotice, uploadFiles: uploadMediaFiles,
    onPostSent: destinationName => setNotice(`Đã gửi bài viết đến ${destinationName}.`, "success"),
  });
  const storyOverlays = createStoryOverlayPresentation({
    sessionId: session.sessionId, userId: session.user.id, tab, mediaUploading, ui: feedUi,
    viewer: storyViewer, actions: storyActions, creation: storyCreation,
    request: apiFetch, name, openVisitor, openMessages: () => switchTab("chat"),
  });

  return (
    <UiLocaleContext.Provider value={uiLocaleContext}>
    <AppLayout
      interpretation={{ request: apiFetch, initialTarget: targetLanguage, accountId: session.user.id }}
      activeTab={tab}
      className={`app-shell modern-shell app-layout ${tab === "contacts" || tab === "notifications" ? "friends-layout-active" : ""} ${tab === "chat" && activeConversation && !desktopSection ? "conversation-open" : ""} ${tab === "chat" && !desktopSection && translationSettingsConversationId === null ? "chat-rail-screen" : ""}`}
      sidebar={<AppSidebar {...shellNavigation.sidebar} />}
      overlays={
        <AppShellOverlays
          qr={qrSurface.overlayProps(connectUrl)}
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
      header={shellHeader}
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
        profile: profilePage,
        travel: <TravelPageSlot key={session.sessionId} request={apiFetch} username={name} sessionKey={session.sessionId} posts={profilePosts} busy={profileState.profilePostsBusy} error={profileState.profilePostsError} more={profileState.profileHasMore} onRetry={()=>void loadProfilePosts(false,true)} onMore={()=>void loadProfilePosts(true)} onOpen={post=>setActivePostId(post.id)} />,
        chat: <>
        {chatSurface.chat}
        {chatSurface.translation}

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
        beforeFeed: feedPage.detail,
        feed: feedPage.feed,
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

        {storyOverlays.viewer}

        </>,
      }}
    >

      {storyOverlays.draft}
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
      {chatOverlays.share}
      {reactionParticipants.dialog}

      {chatOverlays.invite}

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

      <BottomNavigation {...shellNavigation.dock} />
    </AppLayout>
    <PostMediaViewer key={session.sessionId} />
    </UiLocaleContext.Provider>
  );
}