import type { ComponentProps } from "react";
import AppShellHeader from "./AppShellHeader";
import ConversationCategories from "../../features/chat/components/ConversationCategories";
import { userLabel } from "../../shared/utils/userLabel";
import type { useGroupWorkspaceState } from "../../features/chat/hooks/useGroupWorkspaceState";
import type { useFeedUiState } from "../../features/feed/hooks/useFeedUiState";
import type { useProfileState } from "../../features/profile/hooks/useProfileState";
import type { useAppRouteNavigation } from "../router/useAppRouteNavigation";
import type { useAppChatSearchState } from "../hooks/useAppChatSearchState";
import type { useMobileHeaderSearch } from "./useMobileHeaderSearch";
import type { Session } from "../../shared/types/session";

type Header = ComponentProps<typeof AppShellHeader>;
type Routes = Pick<ReturnType<typeof useAppRouteNavigation>, "tab" | "setTab" | "contactsScreen" | "desktopProfileSettings" | "setDesktopProfileSettings" | "visitorUsername">;
type Options = Pick<Header, "mobileChatHeader" | "quickSearch"> & {
  routes: Routes;
  profile: Pick<ReturnType<typeof useProfileState>, "profileMedia" | "isProfileDesktop" | "profileEditorOpen" | "setProfileTimelineOpen" | "setProfileComposerOpen">;
  feed: Pick<ReturnType<typeof useFeedUiState>, "feedFilter" | "feedCommunitiesOpen" | "setFeedFilter" | "setFeedCommunitiesOpen" | "setActivePostId" | "setFeedComposerOpen" | "setFeedCheckInOpen">;
  group: Pick<ReturnType<typeof useGroupWorkspaceState>, "groupWorkspaceMode" | "groupCreateStep" | "quickCreateOpen" | "setChatCreateError" | "setGroupCreateStep" | "setGroupWorkspaceMode" | "setQuickCreateOpen" | "setNewChatMode">;
  chatSearch: Pick<ReturnType<typeof useAppChatSearchState>, "chatListFilter" | "setChatListFilter">;
  mobileSearch: Pick<ReturnType<typeof useMobileHeaderSearch>, "mobileChatHeaderActionsRef">;
  categories: ComponentProps<typeof ConversationCategories>["model"];
  user: Session["user"];
  name: string;
  desktopSection: Header["title"]["desktopSection"];
  activeConversationName?: string;
  hasActiveConversation: boolean;
  translationSettingsOpen: boolean;
  searchResults: boolean;
  desktopProfileOverview: boolean;
  mobileSettingsOpen: boolean;
  notifications: Pick<Header["actions"], "notificationCount" | "notificationBadgeText">;
  switchTab: (tab: Routes["tab"]) => void;
  setFriendQuery: (value: string) => void;
  scanQr: () => void;
  openConnect: () => void;
};

/** Shell presentation owns toolbar visibility and UI actions; controllers retain state. */
export function createShellHeaderPresentation(o: Options) {
  const { routes, profile, feed, group, chatSearch, mobileSearch, switchTab, desktopSection, desktopProfileOverview } = o;
  const { tab, desktopProfileSettings, setDesktopProfileSettings, setTab, contactsScreen } = routes;
  if (routes.visitorUsername || o.searchResults || tab === "market" || tab === "travel" || o.mobileSettingsOpen ||
    (tab === "profile" && desktopProfileOverview && !profile.profileEditorOpen)) return null;
  return <AppShellHeader
    mobileChatHeader={o.mobileChatHeader}
    quickSearch={o.quickSearch}
    title={{
      tab, searchResults: o.searchResults, desktopSection,
      translationSettingsOpen: o.translationSettingsOpen,
      groupWorkspaceMode: group.groupWorkspaceMode, groupCreateStep: group.groupCreateStep,
      activeConversationName: o.activeConversationName,
      contactsDirectory: contactsScreen !== "invitations", contactsOverview: contactsScreen === "overview",
      profileSettings: desktopProfileSettings, profileDesktop: profile.isProfileDesktop,
      profileEditing: Boolean(desktopProfileOverview && profile.profileEditorOpen),
    }}
    feedTabs={{ filter: feed.feedFilter, onChange: next => { feed.setFeedCommunitiesOpen(false); feed.setFeedFilter(next); } }}
    account={{
      username: o.name,
      displayName: userLabel(profile.profileMedia?.displayName || o.user.displayName, o.name),
      onClick: tab === "profile" ? () => { setDesktopProfileSettings(true); profile.setProfileTimelineOpen(false); } : () => switchTab("profile"),
    }}
    actions={{
      ...o.notifications,
      onOpenNotifications: () => switchTab("notifications"),
      chat: {
        mobileMenu: o.mobileChatHeader ? {
          categoryControls: <ConversationCategories model={o.categories} manageOnly />,
          filter: chatSearch.chatListFilter, onFilterChange: chatSearch.setChatListFilter,
          onToggleRail: o.hasActiveConversation ? () => mobileSearch.mobileChatHeaderActionsRef.current?.toggleRail() : undefined,
        } : undefined,
        quickCreateOpen: group.quickCreateOpen,
        onScanQr: o.scanQr,
        onCreateCommunity: () => {
          group.setChatCreateError(""); group.setGroupCreateStep(1);
          group.setGroupWorkspaceMode("create"); group.setQuickCreateOpen(false);
        },
        onToggleQuickCreate: () => group.setQuickCreateOpen(current => !current),
        onCloseQuickCreate: () => group.setQuickCreateOpen(false),
        onConnect: o.openConnect,
        onNewDirect: () => { group.setNewChatMode("direct"); group.setQuickCreateOpen(false); },
        onNewGroup: () => {
          o.setFriendQuery(""); group.setChatCreateError("");
          group.setNewChatMode("group"); group.setQuickCreateOpen(false);
        },
      },
      feed: {
        communitiesOpen: feed.feedCommunitiesOpen,
        onToggleCommunities: () => {
          if (!feed.feedCommunitiesOpen) {
            feed.setActivePostId(null); feed.setFeedComposerOpen(false); feed.setFeedCheckInOpen(false);
          }
          feed.setFeedCommunitiesOpen(current => !current);
        },
      },
      profile: { onNewPost: () => { setDesktopProfileSettings(false); profile.setProfileComposerOpen(true); } },
      notifications: { onNewPost: () => { switchTab("feed"); feed.setFeedComposerOpen(true); } },
      contacts: { onAddFriend: () => { setTab("chat"); group.setNewChatMode("friends"); } },
    }}
  />;
}
