import { expect, it, vi } from "vitest";
import { createChatSurfacePresentation } from "./createChatSurfacePresentation";
import { createChatSectionBindings } from "./createChatSectionBindings";
import type { Conversation } from "../types";

vi.mock("./ChatSection", () => ({ default: () => null }));
vi.mock("./ChatTranslationSection", () => ({ default: () => null }));
vi.mock("./createChatSectionBindings", () => ({ createChatSectionBindings: vi.fn(() => ({ messageText: "saved draft" })) }));

type Options = Parameters<typeof createChatSurfacePresentation>[0];
const conversation: Conversation = {
  id: 7, name: "Chat", type: "direct", memberCount: 2, unreadCount: 0,
  lastMessage: "", online: false, createdAt: "",
};

// The already-tested binding factory is mocked; use only view-facing values here.
function fixture(): Options {
  const noop = vi.fn();
  return {
    bindings: { presentation: { chatFriend: null } } as Options["bindings"],
    tab: "chat", desktopSection: null, translationSettingsConversationId: null,
    commands: {
      notificationBusyId: null, toggleConversationNotifications: noop, clearActiveConversationHistory: noop,
      createGroupChannel: noop, refreshGroupChannels: noop, updateChannelAvatar: noop, selectGroupChannel: noop,
    },
    translation: {
      activeChatTranslationSettings: undefined, effectiveAutoTranslate: false, effectiveTargetLanguage: "en",
      manuallyTranslated: {}, setManuallyTranslated: noop, setTranslationMenuOpen: noop, setTranslationOriginals: noop,
      setTranslations: noop, translationFailures: {}, translationMenuOpen: false, translationOriginals: {},
      translationPending: {}, translations: {},
    },
    translationActions: { changeAutoTranslate: noop, changeTargetLanguage: noop, translateMessage: noop },
    workspace: { chatCreateError: "", directUsername: "", newChatMode: "none", setChatCreateError: noop, setDirectUsername: noop, setNewChatMode: noop },
    contactActions: { actOnFriend: noop, blockContact: noop, unblockContact: noop },
    contactData: { friends: [], friendSyncBusy: false, friendSyncError: "", friendSyncSessionId: "s", refreshFriendConnections: noop },
    friendSearch: { friendBusyIds: new Set(), friendQuery: "", friendResults: [], friendSearchError: false, friendSearching: false, setFriendQuery: noop, setFriendResults: noop, setFriendSearchRetry: noop },
    blocked: { blockedBusy: false },
    search: { chatListFilter: "all", nextChatSearchJumpRevision: noop, setChatListFilter: noop, setChatSearchJump: noop, setQuickSearchOpen: noop },
    mobileSearch: { chatListQuery: "", setChatListQuery: noop },
    locale: { languageSearch: "", setLanguageSearch: noop },
    language: { languageOptions: [], visibleLanguageOptions: [], t: key => key },
    media: { mediaUploading: null, uploadMediaFiles: noop },
    mediaActions: { addChatFiles: noop, setMessageAttachments: noop },
    creation: { createDirect: noop },
    invite: { copyInviteLink: noop, openConnectSurface: noop, shareMyProfile: noop },
    profile: { isProfileDesktop: false },
    rail: { category: { selected: null, items: [] }, revokedIds: new Set(), membershipIds: new Set([7]), search: { active: false, items: [] }, contactMetadata: {} },
    translationPage: { autoTranslate: false, targetLanguage: "en", saveConversationTranslationSettings: noop, session: { token: "", sessionId: "s", user: { id: 1, username: "me", email: "", displayName: "Me" } }, setNotice: noop },
    view: {
      activeConversation: conversation, allChatConversations: [conversation], friendRelationship: () => "none",
      groupActivities: { activities: [], events: [], error: "", refresh: noop, create: noop, vote: noop, setPin: noop },
      groupChannelUnreadAvailable: false, messageInputRef: { current: null },
      chatScrollRefs: { messagesScrollRef: { current: null }, messageScrollAtBottom: { current: true }, ownSendScrollConversation: { current: null }, pendingMessageScrollRestore: { current: null } },
      onOpenStoryReply: noop, onContactSaved: noop, onReactionUsers: noop, onForwardMessage: noop, openVisitor: noop,
      quickSearchControl: null, searchInConversationList: false, setActiveConversationId: noop, setQrOpen: noop,
      switchTab: noop, setTranslationSettingsConversationId: noop,
    },
  };
}

it("keeps chat bindings and callback identity intact on the conversation surface", () => {
  const options = fixture();
  const result = createChatSurfacePresentation(options);
  expect(result.chat?.props).toMatchObject({
    messageText: "saved draft", activeConversation: conversation,
    onOpenStoryReply: options.view.onOpenStoryReply, onContactSaved: options.view.onContactSaved,
    uploadMediaFiles: options.media.uploadMediaFiles, translations: options.translation.translations,
    chatScrollRefs: options.view.chatScrollRefs, visibleConversations: [conversation],
  });
  expect(result.chat?.props.chatFriendRelationship).toBe("none");
  const friendRelationship = vi.fn(() => "accepted" as const);
  const withFriend = createChatSurfacePresentation({ ...options, bindings: { ...options.bindings, presentation: { ...options.bindings.presentation, chatFriend: { id: 8, username: "alice", displayName: "Alice", online: true } } }, view: { ...options.view, friendRelationship } });
  expect(withFriend.chat?.props.chatFriendRelationship).toBe("accepted");
  expect(friendRelationship).toHaveBeenCalledExactlyOnceWith(8);
  expect(result.translation).toBeNull();
  expect(createChatSectionBindings).toHaveBeenCalledWith(options.bindings);
});

it("filters revoked membership and unread state in the Chat surface", () => {
  const options = fixture();
  const revoked = createChatSurfacePresentation({ ...options, rail: { ...options.rail, revokedIds: new Set([7]) } });
  expect(revoked.chat?.props.visibleConversations).toEqual([]);
  expect(revoked.chat?.props.sortedChatListConversations).toEqual([]);
  const unread = createChatSurfacePresentation({ ...options, search: { ...options.search, chatListFilter: "unread" } });
  expect(unread.chat?.props.sortedChatListConversations).toEqual([]);
});

it("only mounts chat on its normal route and translation for the matching conversation", () => {
  const options = fixture();
  expect(createChatSurfacePresentation({ ...options, tab: "feed" })).toEqual({ chat: null, translation: null });
  expect(createChatSurfacePresentation({ ...options, desktopSection: "calls" })).toEqual({ chat: null, translation: null });
  expect(createChatSurfacePresentation({ ...options, desktopSection: "groups" })).toEqual({ chat: null, translation: null });
  expect(createChatSurfacePresentation({ ...options, translationSettingsConversationId: 99 })).toEqual({ chat: null, translation: null });
  const translated = createChatSurfacePresentation({ ...options, translationSettingsConversationId: 7 });
  expect(translated.chat).toBeNull();
  expect(translated.translation?.props).toMatchObject({
    activeConversation: conversation, translationSettingsConversationId: 7,
    saveConversationTranslationSettings: options.translationPage.saveConversationTranslationSettings,
    setTranslationSettingsConversationId: options.view.setTranslationSettingsConversationId,
  });
});
