import { resetChatHistoryOnLogout } from "../lib/chatLogoutReset";
import type { Conversation } from "../types";
import { useMessageData } from "./useMessageData";
import { useGroupManagement } from "./useGroupManagement";
import { useChatPins } from "./useChatPins";
import { useChatPrefetch } from "./useChatPrefetch";
import { useGroupSettingsEscape } from "./useGroupSettingsEscape";
import { useConversationListSearch } from "./useConversationListSearch";
import { useChatQuickSearch } from "./useChatQuickSearch";
import { useChatMessageJumpFocus } from "./useChatMessageJumpFocus";

type MessageOptions = Parameters<typeof useMessageData>[0];
type Options = Omit<MessageOptions, "activeConversationType" | "targetLanguage" | "jumpToMessage"> &
  Omit<Parameters<typeof useGroupManagement>[0], "activeConversationType" | "communityWorkspaceOpen"> & {
  conversations: Conversation[];
  effectiveTargetLanguage: string;
  targetLanguage: string;
  prefetchChat: Parameters<typeof useChatPrefetch>[0]["request"];
  conversationTranslationOverrides: Parameters<typeof useChatPrefetch>[0]["overrides"];
  setGroupMemberViewOpen: NonNullable<Parameters<typeof useGroupSettingsEscape>[2]>;
  chatListQuery: string;
  chatListFilter: Parameters<typeof useConversationListSearch>[0]["filter"];
  categoryId: number | null;
  phoneSearchLayout: boolean;
  desktopSection: "groups" | "calls" | null;
  globalSearch: string;
  chatSearchJump: Parameters<typeof useChatMessageJumpFocus>[0]["jump"];
  lastScrolledSearchJump: Parameters<typeof useChatMessageJumpFocus>[0]["lastScrolledRevision"];
};

/** Active room history, permissions, pins, prefetch and search share the same visit. */
export function useChatRoomRuntime(options: Options) {
  const { session, activeConversationId, conversations, tab, translationPreferencesLoaded, targetLanguage,
    conversationTranslationOverrides, prefetchChat, setGroupMemberViewOpen, chatListQuery, chatListFilter,
    categoryId, phoneSearchLayout, desktopSection, globalSearch, apiFetch, chatSearchJump, lastScrolledSearchJump } = options;
  const activeConversationType = conversations.find(item => item.id === activeConversationId)?.type;
  const history = useMessageData({
    ...options, activeConversationType: activeConversationType ?? null,
    targetLanguage: options.effectiveTargetLanguage, jumpToMessage: chatSearchJump,
  });
  const prefetchConversation = useChatPrefetch({
    request: prefetchChat, sessionId: session?.sessionId, enabled: tab === 'chat' && translationPreferencesLoaded,
    conversations, activeConversationId, targetLanguage, overrides: conversationTranslationOverrides,
  });
  const group = useGroupManagement({ ...options, activeConversationType, communityWorkspaceOpen: false });
  const pins = useChatPins(options);
  useGroupSettingsEscape(group.groupSettingsOpen, group.setGroupSettingsOpen, setGroupMemberViewOpen);
  const conversationListSearch = useConversationListSearch({
    query: chatListQuery, filter: chatListFilter, categoryId,
    sessionId: session?.sessionId, enabled: tab === 'chat' && (!phoneSearchLayout || !desktopSection), request: apiFetch,
  });
  const conversationSearching = !phoneSearchLayout && tab === "chat" && globalSearch.trim().length > 0;
  const chatQuickSearch = useChatQuickSearch({
    keyword: globalSearch, sessionId: session?.sessionId, enabled: !phoneSearchLayout && tab === "chat", request: apiFetch,
  });
  useChatMessageJumpFocus({
    jump: chatSearchJump, activeConversationId, messages: history.messages, lastScrolledRevision: lastScrolledSearchJump,
  });
  return { ...history, ...group, ...pins, resetHistoryOnLogout: () => resetChatHistoryOnLogout(history), prefetchConversation, conversationListSearch, conversationSearching, chatQuickSearch };
}