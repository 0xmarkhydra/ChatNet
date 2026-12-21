import type { ComponentProps } from "react";
import UnifiedContactsPage from "../../features/contacts/components/UnifiedContactsPage";
import NotificationsSection from "../../features/notifications/components/NotificationsSection";
import DiscoverSection from "../../features/discover/components/DiscoverSection";
import SearchResultsPage from "../../features/search/SearchResultsPage";
import MarketSection from "../../features/discover/components/MarketSection";
import type { Session } from "../../shared/types/session";
import type { Tab } from "../../shared/types/navigation";
import { pickViewProps } from "../../shared/utils/pickViewProps";
import type { AppPageContext } from "./routePageContext";

type SecondaryPageKey = "notifications" | "contacts" | "search" | "discover" | "market";

export type SecondaryPageProps = {
  notifications: ComponentProps<typeof NotificationsSection>;
  contacts: ComponentProps<typeof UnifiedContactsPage>;
  search: ComponentProps<typeof SearchResultsPage>;
  discover: ComponentProps<typeof DiscoverSection>;
  market: ComponentProps<typeof MarketSection>;
};

type Notifications = SecondaryPageProps["notifications"];
type Contacts = SecondaryPageProps["contacts"];
type Discover = SecondaryPageProps["discover"];
type Search = SecondaryPageProps["search"];
const fields = {
  contactActions: ["actOnFriend", "declineFriendRequest"],
  routes: ["setContactsScreen", "setDesktopProfileSettings"],
  nearby: ["nearbyBusy", "nearbyRadiusKm", "nearbyResultRadiusKm", "nearbyScanning", "nearbyUntil", "nearbyUsers", "setNearbyRadiusKm"],
} as const;
type Options = {
  feedMutations?: { openPlaceCheckIn: Discover["onCheckIn"]; lastCheckIn: number };
  session: Session; request: Contacts["request"]; targetLanguage: string; tab: Tab;
  searchState: { phoneSearchLayout: boolean; globalSearch: string; setGlobalSearch: Discover["setGlobalSearch"]; mobileQuery: string; setMobileQuery: Discover["setGlobalSearch"] };
  contacts: Pick<Contacts, "friends"> & Pick<Notifications, "friendRequests">;
  contactActions: Pick<Notifications, "actOnFriend" | "declineFriendRequest">;
  friendSearch: Pick<Contacts, "friendQuery" | "setFriendQuery"> & Pick<Notifications, "friendBusyIds"> & Pick<Discover, "friendActionBusy">;
  routes: Pick<Notifications, "setContactsScreen" | "setDesktopProfileSettings">;
  nearby: Pick<Discover, (typeof fields.nearby)[number]>;
  nearbyActions: Pick<Discover, "findNearby" | "stopNearby">;
  notificationConversations: Notifications["conversations"];
  mentions: Pick<Notifications, "postMentions" | "readPostMention" | "manageNotification" | "openMentionPost">;
  contactsContent: Contacts["contactsContent"];
  conversations: Contacts["conversations"];
  friendRelationship: Discover["friendRelationship"];
  navigation: Pick<Notifications, "openVisitor" | "setActiveConversationId" | "setProfileTimelineOpen" | "switchTab"> & Pick<Search, "onOpenProfile" | "onOpenPost" | "renderPosts">;
};

/** Scope header search to its active route, and compose only route-owned page nodes. */
export function createSecondaryPageSlots(o: Options): Pick<AppPageContext, SecondaryPageKey> {
  const { session, request, targetLanguage, tab, searchState: s, contacts, navigation: nav } = o;
  const queryFor = (page: Tab) => s.phoneSearchLayout ? (tab === page ? s.mobileQuery : "") : s.globalSearch;
  return {
    notifications: <NotificationsSection
      {...pickViewProps(o.contactActions, fields.contactActions)}
      {...pickViewProps(o.routes, fields.routes)}
      {...o.mentions}
      conversations={o.notificationConversations} friendBusyIds={o.friendSearch.friendBusyIds} friendRequests={contacts.friendRequests}
      globalSearch={queryFor("notifications")} openVisitor={nav.openVisitor}
      setActiveConversationId={nav.setActiveConversationId} setProfileTimelineOpen={nav.setProfileTimelineOpen} switchTab={nav.switchTab}
    />,
    contacts: <UnifiedContactsPage
      contactsContent={o.contactsContent} conversations={o.conversations} friends={contacts.friends}
      incomingRequests={contacts.friendRequests.filter(friend => friend.direction === "incoming").length}
      request={request} userId={session.user.id} token={session.token} targetLanguage={targetLanguage}
      friendQuery={o.friendSearch.friendQuery} setFriendQuery={o.friendSearch.setFriendQuery}
      mobileSearch={s.phoneSearchLayout && tab === "contacts" ? { query: s.mobileQuery, onQuery: s.setMobileQuery } : undefined}
      onOpenChat={id => { nav.switchTab("chat"); nav.setActiveConversationId(id); }} onNavigate={nav.switchTab}
    />,
    search: <SearchResultsPage request={request} sessionId={session.sessionId} onOpenProfile={nav.onOpenProfile} onOpenPost={nav.onOpenPost} renderPosts={nav.renderPosts} />,
    discover: <DiscoverSection
      username={session.user.username} onCheckIn={o.feedMutations?.openPlaceCheckIn} lastCheckIn={o.feedMutations?.lastCheckIn}
      {...pickViewProps(o.nearby, fields.nearby)}
      {...pickViewProps(o.nearbyActions, ["findNearby", "stopNearby"])}
      request={request} sessionId={session.sessionId} actOnFriend={o.contactActions.actOnFriend}
      friendActionBusy={o.friendSearch.friendActionBusy} friendRelationship={o.friendRelationship}
      globalSearch={queryFor("discover")} scopedHeaderSearch={s.phoneSearchLayout}
      setGlobalSearch={s.phoneSearchLayout ? s.setMobileQuery : s.setGlobalSearch}
      interpretation={{ accountId: session.user.id, initialTarget: targetLanguage }}
    />,
    market: <MarketSection searchQuery={s.globalSearch} apiFetch={request} session={session} switchTab={nav.switchTab} />,
  };
}
