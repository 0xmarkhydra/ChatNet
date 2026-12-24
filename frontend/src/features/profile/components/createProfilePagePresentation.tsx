import type { ComponentProps } from "react";
import { useMatch } from "react-router-dom";
import TravelPageSlot from "./TravelPageSlot";
import ProfileOverviewSection from "./ProfileOverviewSection";
import ProfileSection from "./ProfileSection";
import VisitorProfile from "./VisitorProfile";
import { createProfileOverviewSectionBindings, createProfileSectionBindings } from "./createProfileSectionBindings";
import type { useProfileState } from "../hooks/useProfileState";
import type { useProfileSurfaceUi } from "../hooks/useProfileSurfaceUi";
import type { createProfileEditorPresentation } from "../hooks/createProfileEditorPresentation";
import type { createProfileSettingsPresentation } from "./createProfileSettingsPresentation";
import type { Post } from "../../feed";
import type { Dispatch, SetStateAction } from "react";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

type Overview = ComponentProps<typeof ProfileOverviewSection>;
type Mobile = ComponentProps<typeof ProfileSection>;
type Visitor = ComponentProps<typeof VisitorProfile>;
type Owners = Parameters<typeof createProfileSectionBindings>[0] & Parameters<typeof createProfileOverviewSectionBindings>[0];
type Options = {
  owners: Owners & { state: Pick<ReturnType<typeof useProfileState>, "profilePublicDetailsDraft" | "setProfilePublicDetailsDraft"> };
  surface: Pick<ReturnType<typeof useProfileSurfaceUi>, "desktopProfileOverview" | "mobileSettingsView" | "setMobileSettingsView" | "closeProfileTimeline">;
  editor: ReturnType<typeof createProfileEditorPresentation>;
  settings: ReturnType<typeof createProfileSettingsPresentation>;
  identity: Pick<Overview, "saveProfileIdentity" | "updateProfileImage">;
  common: Pick<Overview, "apiFetch" | "friends" | "loadProfilePosts" | "mediaUploading" | "name" | "openVisitor" | "pendingPost" | "renderPosts" | "session" | "setActivePostId" | "visibleProfilePosts">;
  feed: { postText: string; storyBusy: boolean; setStoryDraft: (draft: { kind: "choose" }) => void; setFeedCheckInOpen: (open: boolean) => void; setFeedFilter: (filter: "saved") => void; setPosts: Dispatch<SetStateAction<Post[]>> };
  media: { addFeedFiles: (files: File[]) => Promise<void> };
  onViewStory: Overview["onViewStory"];
  onProfileQr: () => void;
  mobile: Pick<Mobile, "desktopProfileSettings" | "fetchAccountSessions" | "isStandalone" | "loadBlockedUsers" | "logout" | "messageSoundEnabled" | "nativeNotifications" | "revokeAccountSessions" | "setDesktopProfileSettings" | "setGlobalSearch" | "setTranslationSettingsSearch" | "translationSettingsSearch" | "unblockContact">;
  translationActions: Pick<Mobile, "changeAppLocale" | "changeAutoTranslate" | "changeTargetLanguage">;
  language: Pick<Mobile, "selectedAppLanguage" | "selectedLanguage" | "t" | "visibleLocaleOptions" | "visibleTranslationSettingsOptions">;
  visitorUsername: string | null | undefined;
  visitor: Pick<Visitor, "relationship" | "friendBusy" | "onFriend" | "onReactionUsers" | "onOpenOriginal" | "onRepostChanged" | "onShareToChat" | "onUpdated" | "onEditPost" | "taggedNames" | "updates" | "onDeleted" | "feedback">;
  visitorActions: {
    removeAcceptedFriend: (friend: Parameters<Visitor["onRemoveFriend"]>[0], options: { keepProfileOpen: boolean }) => Promise<void>;
    openDirectByUsername: (username: string) => Promise<unknown>;
  };
  translationPreferencesLoaded: boolean;
};

/** Profile presentation shares composer actions and cache ownership across desktop, mobile and visitor routes. */
export function createProfilePagePresentation(o: Options) {
  const { common, owners, surface, editor, feed, visitorUsername } = o;
  const { session, name, friends, mediaUploading, openVisitor, setActivePostId } = common;
  if (visitorUsername) return <VisitorProfile
    {...o.visitor}
    onRemoveFriend={friend => o.visitorActions.removeAcceptedFriend(friend, { keepProfileOpen: true })}
    onMessage={async username => { await o.visitorActions.openDirectByUsername(username); }}
    key={session.sessionId + ":" + visitorUsername}
    username={visitorUsername}
    mobile={!owners.state.isProfileDesktop}
    friendOnline={friends.some(friend => friend.username === visitorUsername.toLowerCase() && friend.status === "accepted" && !friend.blockedByMe && !friend.blockedByOther && friend.online)}
    request={common.apiFetch}
    currentUser={name}
    token={session.token}
    targetLanguage={o.translationPreferencesLoaded ? owners.translation.targetLanguage : ""}
    onPostOpen={post => {
      feed.setPosts(current => [post, ...current.filter(item => item.id !== post.id)]);
      setActivePostId(post.id);
    }}
    onUserOpen={openVisitor}
  />;

  const actions = {
    onCreateStory: () => feed.setStoryDraft({ kind: "choose" }),
    onViewStory: o.onViewStory,
    onCreateMediaPost: (files: File[]) => { owners.state.setProfileComposerOpen(true); void o.media.addFeedFiles(files); },
    onCheckIn: () => { feed.setFeedCheckInOpen(true); owners.state.setProfileComposerOpen(true); },
    storyBusy: feed.storyBusy || mediaUploading === "story",
  };
  const shared = {
    ...pickViewProps(common, ["apiFetch", "friends", "loadProfilePosts", "mediaUploading", "name", "pendingPost", "renderPosts", "session", "visibleProfilePosts"]),
    updateProfileImage: o.identity.updateProfileImage, ...actions, switchTab: editor.switchTab,
  };
  return <>
    {surface.desktopProfileOverview && <ProfileOverviewSection
      {...createProfileOverviewSectionBindings(owners)}
      {...shared}
      saveProfileIdentity={o.identity.saveProfileIdentity}
      discardDesktopProfileEdits={editor.discardDesktopProfileEdits}
      openVisitor={openVisitor}
      postDraft={feed.postText}
      publicDetailsDraft={owners.state.profilePublicDetailsDraft}
      setPublicDetailsDraft={owners.state.setProfilePublicDetailsDraft}
      setActivePostId={setActivePostId}
    />}
    {!surface.desktopProfileOverview && <ProfileSection
      {...createProfileSectionBindings(owners)}
      {...shared}
      {...o.mobile}
      {...o.translationActions}
      {...o.language}
      {...o.settings}
      onViewFriend={openVisitor}
      onOpenPost={setActivePostId}
      closeProfileTimeline={surface.closeProfileTimeline}
      postText={feed.postText}
      friendCount={friends.filter(friend => friend.status === "accepted").length}
      mobileEditor={editor.mobileEditor}
      settingsView={surface.mobileSettingsView}
      setSettingsView={surface.setMobileSettingsView}
      onProfileQr={o.onProfileQr}
      onSavedPosts={() => { editor.switchTab("feed"); feed.setFeedFilter("saved"); }}
    />}
  </>;
}

/** Render through a component boundary so view refs are passed as props, not read during shell render. */
export function ProfilePageSurface(options: Options) {
  const travel = useMatch("/travel");
  if (travel) {
    const { common, owners } = options;
    const { session, name, apiFetch, loadProfilePosts, setActivePostId } = common;
    const { profilePosts, profilePostsBusy, profilePostsError, profileHasMore } = owners.state;
    return <TravelPageSlot key={session.sessionId} request={apiFetch} username={name}
      displayName={owners.state.profileMedia?.displayName || session.user.displayName || name}
      sessionKey={session.sessionId} posts={profilePosts} busy={profilePostsBusy}
      error={profilePostsError} more={profileHasMore}
      onRetry={() => void loadProfilePosts(false, true)}
      onMore={() => void loadProfilePosts(true)}
      onOpen={post => setActivePostId(post.id)} onOpenId={setActivePostId}
      onCheckIn={() => { options.feed.setFeedCheckInOpen(true); owners.state.setProfileComposerOpen(true); }} />;
  }
  return createProfilePagePresentation(options);
}
