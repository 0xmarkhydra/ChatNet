import type { ComponentProps } from "react";
import type AppQuickSearch from "./AppQuickSearch";
import type { useMobileHeaderSearch } from "./useMobileHeaderSearch";

type Mobile = ComponentProps<typeof AppQuickSearch>["mobile"];
type Search = Pick<ReturnType<typeof useMobileHeaderSearch>, "mobileChatSurface" | "mobileHeaderSearch" | "mobileChannelQuery" | "mobileQuery" | "setMobileQuery" | "setMobileChannelQuery" | "mobileChatHeaderActionsRef">;

/** Resolve mobile search targets and hide search on route-owned detail surfaces. */
export function createMobileSearchPresentation({ search, phoneSearchLayout, tab, desktopSection, translationSettingsConversationId, activeConversation, pathname, feedRoutePostId }: {
  search: Search;
  phoneSearchLayout: boolean;
  tab: ComponentProps<typeof AppQuickSearch>["tab"];
  desktopSection: "groups" | "calls" | null;
  translationSettingsConversationId: number | null;
  activeConversation: { type: string; hasTopics?: boolean } | null | undefined;
  pathname: string;
  feedRoutePostId: number;
}) {
  const { mobileChatSurface, mobileHeaderSearch, mobileChannelQuery, mobileQuery, setMobileQuery, setMobileChannelQuery, mobileChatHeaderActionsRef } = search;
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
  const mobile: Mobile = chatHeaderSearch ?? (phoneSearchLayout && (translationSettingsConversationId !== null || pathname.endsWith('/translation') || (tab === 'feed' && feedRoutePostId > 0)) ? null : mobileHeaderSearch);
  return { searchInConversationList, mobileChatHeader, mobile, onMobileOpen: mobileChatHeader ? () => mobileChatHeaderActionsRef.current?.prepareSearch() : undefined };
}
