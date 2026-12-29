// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, expect, it, vi } from "vitest";
import AppComposerOverlays from "./AppComposerOverlays";
import type { Post } from "../../features/feed/types";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
vi.mock("../../features/feed/components/FeedComposerOverlay", () => ({
  default: () => <div data-testid="feed-composer">Feed composer</div>,
}));
vi.mock("../../features/profile/components/ProfileComposerOverlay", () => ({
  default: () => <div data-testid="profile-composer">Profile composer</div>,
}));

const cleanup: Array<() => void> = [];
afterEach(() => {
  while (cleanup.length) cleanup.pop()!();
});

function renderComposer({
  tab = "feed",
  feedComposerOpen = false,
  profileComposerOpen = false,
  profileTimelineVisible = false,
  editingPost = null,
}: {
  tab?: "feed" | "profile" | "chat" | "travel" | "discover";
  feedComposerOpen?: boolean;
  profileComposerOpen?: boolean;
  profileTimelineVisible?: boolean;
  editingPost?: Post | null;
} = {}) {
  const container = document.createElement("div");
  document.body.append(container);
  const root = createRoot(container);
  act(() => root.render(
    <AppComposerOverlays
      tab={tab}
      feedComposerOpen={feedComposerOpen}
      profileComposerOpen={profileComposerOpen}
      profileTimelineVisible={profileTimelineVisible}
      editingPost={editingPost}
      mediaUploading={null}
      pendingPost={null}
      postComposer={<p>Draft</p>}
      postEditBusy={false}
      restoreDraftAfterEdit={vi.fn()}
      setFeedCheckInOpen={vi.fn()}
      setFeedComposerOpen={vi.fn()}
      setProfileComposerOpen={vi.fn()}
    />,
  ));
  cleanup.push(() => {
    act(() => root.unmount());
    container.remove();
  });
  return container;
}

it("shows the feed composer only on feed", () => {
  expect(renderComposer({ tab: "feed", feedComposerOpen: true }).querySelector('[data-testid="feed-composer"]')).not.toBeNull();
  expect(renderComposer({ tab: "chat", feedComposerOpen: true }).querySelector('[data-testid="feed-composer"]')).toBeNull();
});

it("shows the profile composer only for a visible own timeline", () => {
  expect(renderComposer({ tab: "profile", profileComposerOpen: true, profileTimelineVisible: true }).querySelector('[data-testid="profile-composer"]')).not.toBeNull();
});

it("does not show the profile composer outside profile surfaces", () => {
  expect(renderComposer({ tab: "profile", profileComposerOpen: true }).querySelector('[data-testid="profile-composer"]')).toBeNull();
  expect(renderComposer({ tab: "chat", profileComposerOpen: true, profileTimelineVisible: true }).querySelector('[data-testid="profile-composer"]')).toBeNull();
});

it("does not mount hidden composer overlays", () => {
  const container = renderComposer({ tab: "feed" });
  expect(container.querySelector('[data-testid="feed-composer"]')).toBeNull();
  expect(container.querySelector('[data-testid="profile-composer"]')).toBeNull();
});

it("opens travel check-ins using the existing profile composer", () => {
  const container = renderComposer({ tab: "travel", profileComposerOpen: true, feedComposerOpen: true });
  expect(container.querySelector('[data-testid="profile-composer"]')).not.toBeNull();
  expect(container.querySelector('[data-testid="feed-composer"]')).toBeNull();
});

it("shows the feed composer for an edit on any page that lists the post", () => {
  const post = { id: 7, author: "me", content: "Hello" } as Post;
  for (const tab of ["discover", "profile", "chat"] as const)
    expect(renderComposer({ tab, feedComposerOpen: true, editingPost: post }).querySelector('[data-testid="feed-composer"]')).not.toBeNull();
});
