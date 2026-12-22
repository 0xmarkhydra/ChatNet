import { profileUsernameFromPath } from "../../shared/utils/profilePath";
import { feedPostIdFromPath } from '../../shared/utils/feedPostPath';
import type { Tab } from "../../shared/types/navigation";

export const TAB_PATH: Record<Tab, string> = {
  chat: "/chat",
  contacts: "/contacts",
  discover: "/discover",
  market: "/marketplace",
  feed: "/",
  profile: "/profile",
  notifications: "/notifications",
  travel: "/travel",
};

export const ROUTE = {
  calls: "/calls",
  settings: "/settings",
  search: "/search",
} as const;

// Keep the existing public helper names while adopting the canonical profile path.
export { profilePath as visitorProfilePath, profileUsernameFromPath as visitorUsernameFromPath } from "../../shared/utils/profilePath";

export { feedPostIdFromPath, feedPostPath } from "../../shared/utils/feedPostPath";

/** Stable shareable chat detail route; only positive safe integer IDs are valid. */
export function chatConversationPath(id: number): string {
  return `${TAB_PATH.chat}/${id}`;
}

export function chatConversationIdFromPath(pathname: string): number | null {
  const match = /^\/chat\/([1-9]\d*)\/?$/.exec(pathname);
  if (!match) return null;
  const id = Number(match[1]);
  return Number.isSafeInteger(id) ? id : null;
}

/** Choose a useful parent destination for unsupported deep links. */
export function fallbackPathForRoute(pathname: string): string {
  const segment = pathname.split("/")[1];
  switch (segment) {
    case "stories":
    case "feed": return TAB_PATH.feed;
    case "profile":
    case "users": return TAB_PATH.profile;
    case "settings": return ROUTE.settings;
    case "calls": return "/contacts/calls";
    case "contacts": return TAB_PATH.contacts;
    case "discover":
    case "search": return TAB_PATH.discover;
    case "marketplace": return TAB_PATH.market;
    case "notifications": return TAB_PATH.notifications;
    case "travel": return TAB_PATH.travel;
    default: return TAB_PATH.chat;
  }
}

/** Keep route ownership in app; business state stays with the owning feature. */
export function tabFromPath(pathname: string, legacyTab?: string | null): Tab {
  const segment = pathname.split("/")[1].toLowerCase();
  if (feedPostIdFromPath(pathname) !== null) return "feed";
  if (segment === "feed" || segment === "stories") return "feed";
  if (pathname === "/") {
    return legacyTab && Object.hasOwn(TAB_PATH, legacyTab) ? legacyTab as Tab : "feed";
  }
  if (segment === "calls") return "contacts";
  if (segment === "search") return "discover";
  if (segment === "settings" || segment === "users") return "profile";
  const tab = (Object.keys(TAB_PATH) as Tab[]).find(
    (key) => TAB_PATH[key].slice(1) === segment,
  );
  if (tab) return tab;
  return profileUsernameFromPath(pathname) !== null ? "profile" : "chat";
}