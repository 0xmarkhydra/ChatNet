import { useCallback, useRef } from "react";
import { useScopedState } from "../../shared/hooks/useScopedState";
import type { Tab } from "../../shared/types/navigation";
import type { MobileChatHeaderActions } from "../../features/chat/components/ChatSectionProps";
import type { MobileProfileSettingsView } from "../../features/profile/components/MobileProfileSettings";
import type { Dispatch, SetStateAction } from "react";

/** Search belongs to a route/room visit. A late setter cannot modify a different visit. */
export function useMobileHeaderSearch({ sessionId, routeLocation, tab, phoneSearchLayout, desktopSection, activeConversationId, selectedChannelId, feedFilter, feedCommunitiesOpen, chatListFilter, profileTimelineOpen, mobileSettingsView, translationSettingsConversationId, desktopChatListQuery, setDesktopChatListQuery, activePostId, globalSearch }: {
  sessionId: string | null;
  routeLocation: { pathname: string; search: string };
  tab: Tab; phoneSearchLayout: boolean; desktopSection: "groups" | "calls" | null;
  activeConversationId: number | null; selectedChannelId: number;
  feedFilter: string; feedCommunitiesOpen: boolean; chatListFilter: "all" | "unread" | "groups";
  profileTimelineOpen: boolean; mobileSettingsView: MobileProfileSettingsView;
  translationSettingsConversationId: number | null;
  desktopChatListQuery: string; setDesktopChatListQuery: Dispatch<SetStateAction<string>>;
  activePostId: number | null; globalSearch: string;
}) {
  const [mobileChatSurface, setMobileChatSurface] = useScopedState<"conversations" | "channels" | null>(phoneSearchLayout && tab === "chat" ? JSON.stringify([sessionId, activeConversationId, desktopSection]) : null, null);
  const mobileSearchScope = JSON.stringify([sessionId, routeLocation.pathname, routeLocation.search, tab, feedFilter, feedCommunitiesOpen, chatListFilter, profileTimelineOpen, mobileSettingsView, desktopSection, activeConversationId, selectedChannelId, translationSettingsConversationId, mobileChatSurface]);
  const [mobileQuery, setMobileQuery] = useScopedState(phoneSearchLayout ? mobileSearchScope : null, '');
  const mobileHeaderSearch = phoneSearchLayout ? { scope: mobileSearchScope, query: mobileQuery, onQuery: setMobileQuery } : undefined;
  const [mobileChannelQuery, setMobileChannelQuery] = useScopedState(phoneSearchLayout ? mobileSearchScope : null, '');
  const mobileChatHeaderActionsRef = useRef<MobileChatHeaderActions | null>(null);
  const registerMobileChatHeaderActions = useCallback((actions: MobileChatHeaderActions | null) => {
    mobileChatHeaderActionsRef.current = actions;
  }, []);
  const chatListQuery = phoneSearchLayout ? (tab === 'chat' && !desktopSection ? mobileQuery : '') : desktopChatListQuery;
  const setChatListQuery = phoneSearchLayout ? setMobileQuery : setDesktopChatListQuery;
  const feedQuery = phoneSearchLayout ? (tab === 'feed' && !feedCommunitiesOpen && !activePostId ? mobileQuery : '') : globalSearch;
  return { mobileChatSurface, setMobileChatSurface, mobileQuery, setMobileQuery, mobileHeaderSearch, mobileChannelQuery, setMobileChannelQuery, mobileChatHeaderActionsRef, registerMobileChatHeaderActions, chatListQuery, setChatListQuery, feedQuery };
}
