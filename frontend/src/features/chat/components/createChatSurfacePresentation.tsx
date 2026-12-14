import type { ComponentProps } from "react";
import type { Tab } from "../../../shared/types/navigation";
import { pickViewProps } from "../../../shared/utils/pickViewProps";
import ChatSection from "./ChatSection";
import ChatTranslationSection from "./ChatTranslationSection";
import { createChatSectionBindings } from "./createChatSectionBindings";
import { selectConversationRail } from "../lib/conversationRailSelectors";

type View = ComponentProps<typeof ChatSection>;
type Translation = ComponentProps<typeof ChatTranslationSection>;
const fields = {
  commands: ["notificationBusyId", "toggleConversationNotifications", "clearActiveConversationHistory", "createGroupChannel", "refreshGroupChannels", "updateChannelAvatar", "selectGroupChannel"],
  translation: ["activeChatTranslationSettings", "effectiveAutoTranslate", "effectiveTargetLanguage", "manuallyTranslated", "setManuallyTranslated", "setTranslationMenuOpen", "setTranslationOriginals", "setTranslations", "translationFailures", "translationMenuOpen", "translationOriginals", "translationPending", "translations"],
  translationActions: ["changeAutoTranslate", "changeTargetLanguage", "translateMessage"],
  workspace: ["chatCreateError", "directUsername", "newChatMode", "setChatCreateError", "setDirectUsername", "setNewChatMode"],
  contactActions: ["actOnFriend", "blockContact", "unblockContact"],
  contactData: ["friends", "friendSyncBusy", "friendSyncError", "friendSyncSessionId", "refreshFriendConnections"],
  friendSearch: ["friendBusyIds", "friendQuery", "friendResults", "friendSearchError", "friendSearching", "setFriendQuery", "setFriendResults", "setFriendSearchRetry"],
  blocked: ["blockedBusy"],
  search: ["chatListFilter", "nextChatSearchJumpRevision", "setChatListFilter", "setChatSearchJump", "setQuickSearchOpen"],
  mobileSearch: ["chatListQuery", "setChatListQuery"],
  locale: ["languageSearch", "setLanguageSearch"],
  language: ["languageOptions", "visibleLanguageOptions", "t"],
  media: ["mediaUploading", "uploadMediaFiles"],
  mediaActions: ["addChatFiles", "setMessageAttachments"],
  creation: ["createDirect"],
  invite: ["copyInviteLink", "openConnectSurface", "shareMyProfile"],
  profile: ["isProfileDesktop"],
} as const satisfies Record<string, readonly (keyof View)[]>;
type Owners = { [Group in keyof typeof fields]: Pick<View, (typeof fields)[Group][number]> };

type Options = Owners & {
  bindings: Parameters<typeof createChatSectionBindings>[0];
  rail: Pick<Parameters<typeof selectConversationRail>[0], "category" | "revokedIds" | "membershipIds" | "search" | "contactMetadata">;
  tab: Tab;
  desktopSection: "groups" | "calls" | null;
  translationSettingsConversationId: number | null;
  translationPage: Pick<Translation, "autoTranslate" | "targetLanguage" | "saveConversationTranslationSettings" | "session" | "setNotice">;
  view: Pick<View, "onOpenStoryReply" | "onContactSaved" | "activeConversation" | "allChatConversations" | "friendRelationship" | "groupActivities" | "groupChannelUnreadAvailable" | "messageInputRef" | "chatScrollRefs" | "onReactionUsers" | "onForwardMessage" | "openVisitor" | "quickSearchControl" | "searchInConversationList" | "mobileHeaderSearch" | "setActiveConversationId" | "setQrOpen" | "switchTab" | "setTranslationSettingsConversationId">;
};

/** Route-owned Chat surfaces; keep view-only contracts explicit and runtime owners mounted. */
export function createChatSurfacePresentation(options: Options) {
  const { tab, desktopSection, translationSettingsConversationId, view } = options;
  const conversation = view.activeConversation;
  return {
    chat: tab === "chat" && desktopSection === null && translationSettingsConversationId === null ? (
      <ChatSection
        {...createChatSectionBindings(options.bindings)}
        {...pickViewProps(options.commands, fields.commands)}
        {...pickViewProps(options.translation, fields.translation)}
        {...pickViewProps(options.translationActions, fields.translationActions)}
        {...pickViewProps(options.workspace, fields.workspace)}
        {...pickViewProps(options.contactActions, fields.contactActions)}
        {...pickViewProps(options.contactData, fields.contactData)}
        {...pickViewProps(options.friendSearch, fields.friendSearch)}
        {...pickViewProps(options.blocked, fields.blocked)}
        {...pickViewProps(options.search, fields.search)}
        {...pickViewProps(options.mobileSearch, fields.mobileSearch)}
        {...pickViewProps(options.locale, fields.locale)}
        {...pickViewProps(options.language, fields.language)}
        {...pickViewProps(options.media, fields.media)}
        {...pickViewProps(options.mediaActions, fields.mediaActions)}
        {...pickViewProps(options.creation, fields.creation)}
        {...pickViewProps(options.invite, fields.invite)}
        {...pickViewProps(options.profile, fields.profile)}
        {...selectConversationRail({ ...options.rail, displayConversations: view.allChatConversations, query: options.mobileSearch.chatListQuery, filter: options.search.chatListFilter })}
        {...view}
        chatFriendRelationship={options.bindings.presentation.chatFriend ? view.friendRelationship(options.bindings.presentation.chatFriend.id) : "none"}
      />
    ) : null,
    translation: tab === "chat" && translationSettingsConversationId !== null && conversation?.id === translationSettingsConversationId ? (
      <ChatTranslationSection
        {...options.translationPage}
        activeConversation={conversation}
        activeChatTranslationSettings={options.translation.activeChatTranslationSettings}
        languageOptions={options.language.languageOptions}
        setTranslationSettingsConversationId={view.setTranslationSettingsConversationId}
        translationSettingsConversationId={translationSettingsConversationId}
      />
    ) : null,
  };
}