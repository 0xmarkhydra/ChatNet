import type { ComponentProps, ReactElement } from "react";
import { expect, it, vi } from "vitest";
import type { FriendConnection } from "../../contacts";
import type { Post } from "../../feed";
import type ProfileOverviewSection from "./ProfileOverviewSection";
import type ProfileSection from "./ProfileSection";
import type VisitorProfile from "./VisitorProfile";
import { createProfilePagePresentation } from "./createProfilePagePresentation";

vi.mock("./ProfileOverviewSection", () => ({ default: () => null }));
vi.mock("./ProfileSection", () => ({ default: () => null }));
vi.mock("./VisitorProfile", () => ({ default: () => null }));
vi.mock("./createProfileSectionBindings", () => ({
  createProfileOverviewSectionBindings: vi.fn(() => ({})),
  createProfileSectionBindings: vi.fn(() => ({})),
}));

type Options = Parameters<typeof createProfilePagePresentation>[0];
const post: Post = { id: 7, author: "alice", content: "New", likes: 0, liked: false, comments: [], createdAt: "" };
const other: Post = { ...post, id: 8 };
function fixture(): Options {
  const noop = vi.fn();
  // Binding factories are independently covered. This fixture exercises the page-specific contracts.
  const owners = {
    state: { isProfileDesktop: true, setProfileComposerOpen: vi.fn(), profilePublicDetailsDraft: { workplace: "", school: "" }, setProfilePublicDetailsDraft: noop },
    translation: { targetLanguage: "en" },
  } as unknown as Options["owners"];
  const friends = [
    { id: 2, username: "alice", displayName: "Alice", status: "accepted", online: true },
    { id: 3, username: "bob", displayName: "Bob", status: "accepted", online: true, blockedByMe: true },
    { id: 4, username: "carol", displayName: "Carol", status: "incoming", online: true },
  ] as FriendConnection[];
  return {
    owners,
    surface: { desktopProfileOverview: true, mobileSettingsView: null, setMobileSettingsView: noop, closeProfileTimeline: noop },
    editor: { discardDesktopProfileEdits: noop, mobileEditor: {} as Options["editor"]["mobileEditor"], switchTab: vi.fn() },
    settings: { profileIdentityForm: <div />, profilePrivacyControls: <div /> },
    identity: { saveProfileIdentity: noop, updateProfileImage: noop },
    common: { apiFetch: noop, friends, loadProfilePosts: noop, mediaUploading: null, name: "me", openVisitor: noop, pendingPost: null, renderPosts: () => [], session: { sessionId: "A", token: "", user: { id: 1, username: "me", displayName: "Me", email: "" } }, setActivePostId: vi.fn(), visibleProfilePosts: [post] },
    feed: { postText: "draft", storyBusy: false, setStoryDraft: vi.fn(), setFeedCheckInOpen: vi.fn(), setFeedComposerOpen: vi.fn(), setFeedFilter: vi.fn(), setPosts: vi.fn() },
    media: { addFeedFiles: vi.fn(async () => {}) },
    onViewStory: undefined, onProfileQr: noop,
    mobile: {} as Options["mobile"], translationActions: {} as Options["translationActions"], language: {} as Options["language"],
    visitorUsername: undefined, translationPreferencesLoaded: true,
    visitorActions: { removeAcceptedFriend: vi.fn(async () => {}), openDirectByUsername: vi.fn() },
    visitor: { relationship: () => "accepted", friendBusy: null, onFriend: noop, onReactionUsers: noop, onOpenOriginal: noop, onRepostChanged: noop, onShareToChat: noop, onUpdated: noop, onEditPost: noop, taggedNames: {}, updates: [post], onDeleted: noop, feedback: noop },
  };
}
function ownPage(o: Options) {
  return createProfilePagePresentation(o).props.children as [ReactElement<ComponentProps<typeof ProfileOverviewSection>> | false, ReactElement<ComponentProps<typeof ProfileSection>> | false];
}
it("shares composer actions and the same draft across desktop and mobile profile surfaces", () => {
  const o = fixture();
  const [desktop, mobileHidden] = ownPage(o);
  expect(mobileHidden).toBe(false);
  if (!desktop) throw new Error("missing desktop");
  expect(desktop.props.postDraft).toBe("draft");
  expect(desktop.props.visibleProfilePosts).toBe(o.common.visibleProfilePosts);
  desktop.props.onCreateStory();
  desktop.props.onCreateMediaPost([]);
  desktop.props.onCheckIn();
  expect(o.feed.setStoryDraft).toHaveBeenCalledWith({ kind: "choose" });
  expect(o.media.addFeedFiles).toHaveBeenCalledWith([]);
  expect(o.feed.setFeedCheckInOpen).toHaveBeenCalledWith(true);
  expect(o.owners.state.setProfileComposerOpen).toHaveBeenCalledTimes(2);
  const [desktopHidden, mobile] = ownPage({ ...o, surface: { ...o.surface, desktopProfileOverview: false }, common: { ...o.common, mediaUploading: "story" } });
  expect(desktopHidden).toBe(false);
  if (!mobile) throw new Error("missing mobile");
  expect(mobile.props.postText).toBe("draft");
  expect(mobile.props.storyBusy).toBe(true);
  expect(mobile.props.friendCount).toBe(2);
  mobile.props.onSavedPosts();
  expect(o.editor.switchTab).toHaveBeenCalledWith("feed");
  expect(o.feed.setFeedFilter).toHaveBeenCalledWith("saved");
});
it("isolates visitor identity and synchronizes the opened post immutably with the feed", async () => {
  const o = fixture();
  const view = createProfilePagePresentation({ ...o, visitorUsername: "Alice" }) as ReactElement<ComponentProps<typeof VisitorProfile>>;
  expect(view.key).toBe("A:Alice");
  expect(view.props.friendOnline).toBe(true);
  expect(view.props.targetLanguage).toBe("en");
  const friend = { id: 2, username: "alice", displayName: "Alice" } as Parameters<typeof view.props.onRemoveFriend>[0];
  await view.props.onRemoveFriend(friend);
  await view.props.onMessage("alice");
  expect(o.visitorActions.removeAcceptedFriend).toHaveBeenCalledWith(friend, { keepProfileOpen: true });
  expect(o.visitorActions.openDirectByUsername).toHaveBeenCalledWith("alice");
  view.props.onPostOpen(post);
  const update = vi.mocked(o.feed.setPosts).mock.calls[0][0];
  if (typeof update !== "function") throw new Error("expected functional cache update");
  const old = [{ ...post, content: "Old" }, other];
  expect(update(old)).toEqual([post, other]);
  expect(old[0].content).toBe("Old");
  expect(o.common.setActivePostId).toHaveBeenCalledWith(7);
  const blocked = createProfilePagePresentation({ ...o, visitorUsername: "bob", translationPreferencesLoaded: false }) as ReactElement<ComponentProps<typeof VisitorProfile>>;
  expect(blocked.props.friendOnline).toBe(false);
  expect(blocked.props.targetLanguage).toBe("");
  const incoming = createProfilePagePresentation({ ...o, visitorUsername: "carol" }) as ReactElement<ComponentProps<typeof VisitorProfile>>;
  expect(incoming.props.friendOnline).toBe(false);
});