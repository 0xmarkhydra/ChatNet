import type { Tab } from "@/shared/types/navigation";

/** Opens an edit in the composer the current page can show: the profile one on the own timeline and on travel, the feed one everywhere else. */
export function editComposerFor(tab: Tab, profileTimelineVisible: boolean): "profile" | "feed" {
  return tab === "travel" || (tab === "profile" && profileTimelineVisible) ? "profile" : "feed";
}
