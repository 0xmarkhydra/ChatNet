import { useUiTranslation } from '@/shared/i18n/locale'
import { StoryHighlights } from '../../feed'
import ProfileEditorPage from "./ProfileEditorPage";
import { profileAssetUrl } from "../../../shared/ui/UserAvatar";
import ProfilePage from "./ProfilePage";
import ProfileNote from "./ProfileNote";
import ProfileAvatarPicker from "./ProfileAvatarPicker";
import { profileAboutCardClass } from "./profilePageStyles";
import type { UserPrivacy, ProfileMediaState, ProfilePublicDetails } from "../types";
import type { FriendConnection } from "../../contacts";
import { type Post } from "../../feed";
import { FormEvent, useState, type SetStateAction } from "react";
import { GroupAvatarEditor } from "../../chat";
import { type Session } from "../../../shared/types/session";
import type { Tab } from "../../../shared/types/navigation";
import type { Dispatch, RefObject, ReactNode } from "react";

export type ProfileOverviewSectionProps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  avatarFileInputRef: RefObject<HTMLInputElement | null>;
  changePrivacy: (key: keyof UserPrivacy) => Promise<void>;
  coverFileInputRef: RefObject<HTMLInputElement | null>;
  discardDesktopProfileEdits: () => void;
  friends: FriendConnection[];
  loadProfilePosts: (more?: boolean, force?: boolean) => Promise<void>;
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  name: string;
  openVisitor: (username: string) => void;
  onCreateStory: () => void;
  onViewStory?: () => void;
  pendingPost: Post | null;
  postDraft: string;
  onCreateMediaPost: (files: File[]) => void;
  onCheckIn: () => void;
  storyBusy: boolean;
  privacy: UserPrivacy | null;
  privacyBusy: boolean;
  privacyError: string;
  privacyLoading: boolean;
  profileBioDraft: string;
  profileBusy: "avatar" | "cover" | null;
  profileCityDraft: string;
  publicDetailsDraft: ProfilePublicDetails;
  setPublicDetailsDraft: (value: ProfilePublicDetails) => void;
  profileDisplayNameDraft: string;
  profileEditorOpen: boolean;
  profileHasMore: boolean;
  profileMedia: ProfileMediaState | null;
  profilePosts: Post[];
  profilePostsBusy: boolean;
  profilePostsError: string;
  profileSaving: boolean;
  profileUsernameDraft: string;
  renderPosts: (items: Post[], showSave?: boolean, onOpen?: (id: number) => void, layout?: "classic" | "thread") => ReactNode[];
  saveProfileIdentity: (event: FormEvent) => Promise<void>;
  session: Session;
  setActivePostId: Dispatch<SetStateAction<number | null>>;
  setPrivacyRetry: Dispatch<SetStateAction<number>>;
  setProfileBioDraft: Dispatch<SetStateAction<string>>;
  setProfileCityDraft: Dispatch<SetStateAction<string>>;
  setProfileComposerOpen: Dispatch<SetStateAction<boolean>>;
  setProfileDisplayNameDraft: Dispatch<SetStateAction<string>>;
  setProfileEditorOpen: Dispatch<SetStateAction<boolean>>;
  setProfileUsernameDraft: Dispatch<SetStateAction<string>>;
  switchTab: (nextTab: Tab) => void;
  updateProfileImage: (kind: "avatar" | "cover", file?: File | null) => Promise<boolean>;
  visibleProfilePosts: Post[];
};

export default function ProfileOverviewSection({
  apiFetch,
  avatarFileInputRef,
  changePrivacy,
  coverFileInputRef,
  discardDesktopProfileEdits,
  friends,
  loadProfilePosts,
  mediaUploading,
  name,
  openVisitor,
  onCreateStory,
  onViewStory,
  pendingPost,
  postDraft,
  onCreateMediaPost,
  onCheckIn,
  storyBusy,
  privacy,
  privacyBusy,
  privacyError,
  privacyLoading,
  profileBioDraft,
  profileBusy,
  profileCityDraft,
  publicDetailsDraft,
  setPublicDetailsDraft,
  profileDisplayNameDraft,
  profileEditorOpen,
  profileHasMore,
  profileMedia,
  profilePosts,
  profilePostsBusy,
  profilePostsError,
  profileSaving,
  profileUsernameDraft,
  renderPosts,
  saveProfileIdentity,
  session,
  setActivePostId,
  setPrivacyRetry,
  setProfileBioDraft,
  setProfileCityDraft,
  setProfileComposerOpen,
  setProfileDisplayNameDraft,
  setProfileEditorOpen,
  setProfileUsernameDraft,
  switchTab,
  updateProfileImage,
  visibleProfilePosts,
}: ProfileOverviewSectionProps) {
  const trUi = useUiTranslation()

  const [avatarPicker, setAvatarPicker] = useState<{ opener: HTMLButtonElement | null } | null>(null);
  const [coverEditorOpen, setCoverEditorOpen] = useState(false);
  const openAvatarPicker = (opener: HTMLButtonElement | null) => setAvatarPicker({ opener });
  return (
      <>
            <input
              ref={coverFileInputRef}
              className="hidden-media-input"
              type="file"
              accept="image/*"
              aria-label={trUi("profile.selectCover")}
              onChange={(event) => {
                const file = event.currentTarget.files?.[0];
                event.currentTarget.value = "";
                void updateProfileImage("cover", file);
              }}
            />
            {profileEditorOpen ? (
              <ProfileEditorPage
                username={name}
                displayName={
                  profileMedia?.displayName || session.user.displayName || name
                }
                profile={profileMedia}
                coverUrl={
                  profileMedia?.coverSet
                    ? profileAssetUrl(name, "cover", profileMedia.updatedAt)
                    : undefined
                }
                displayNameDraft={profileDisplayNameDraft}
                setDisplayNameDraft={setProfileDisplayNameDraft}
                usernameDraft={profileUsernameDraft}
                setUsernameDraft={setProfileUsernameDraft}
                bioDraft={profileBioDraft}
                setBioDraft={setProfileBioDraft}
                cityDraft={profileCityDraft}
                publicDetailsDraft={publicDetailsDraft}
                setPublicDetailsDraft={setPublicDetailsDraft}
                setCityDraft={setProfileCityDraft}
                profileSaving={profileSaving}
                mediaBusy={profileBusy !== null || mediaUploading === "profile"}
                privacy={privacy}
                privacyBusy={privacyBusy}
                privacyLoading={privacyLoading}
                privacyError={privacyError}
                retryPrivacy={() => setPrivacyRetry((n) => n + 1)}
                changePrivacy={changePrivacy}
                onSave={saveProfileIdentity}
                onDiscard={discardDesktopProfileEdits}
                onChangeAvatar={openAvatarPicker}
                onChangeCover={() => setCoverEditorOpen(true)}
              />
            ) : (
              <ProfilePage
                request={apiFetch}
                sessionKey={session.sessionId}
                highlights={<StoryHighlights onCreateStory={onCreateStory} key={session.sessionId + ":" + name} request={apiFetch} username={name} className={profileAboutCardClass} owner />}
                username={name}
                displayName={
                  profileMedia?.displayName || session.user.displayName || name
                }
                email={session.user.email}
                bio={profileMedia?.bio}
                city={profileMedia?.city}
                workplace={profileMedia?.workplace}
                school={profileMedia?.school}
                coverUrl={
                  profileMedia?.coverSet
                    ? profileAssetUrl(name, "cover", profileMedia.updatedAt)
                    : undefined
                }
                coverSet={Boolean(profileMedia?.coverSet)}
                avatarSet={Boolean(profileMedia?.avatarSet)}
                avatarVersion={profileMedia?.updatedAt}
                editBusy={profileBusy !== null || mediaUploading === "profile"}
                friends={friends}
                posts={profilePosts}
                pendingPost={pendingPost}
                postDraft={postDraft}
                onCreateMediaPost={onCreateMediaPost}
                onCreateStory={onCreateStory}
                onViewStory={onViewStory}
                onCheckIn={onCheckIn}
                composerPending={Boolean(pendingPost) || mediaUploading === 'feed'}
                storyBusy={storyBusy}
                postsBusy={profilePostsBusy}
                postsError={profilePostsError}
                hasMorePosts={profileHasMore}
                postCards={keep => renderPosts(keep ? visibleProfilePosts.filter(keep) : visibleProfilePosts, false, undefined, "thread")}
                profileNote={
                  <ProfileNote
                    key={session.sessionId + ":desktop-note"}
                    username={name}
                    owner
                    request={apiFetch}
                  />
                }
                onEditProfile={() => setProfileEditorOpen(true)}
                onChangeAvatar={openAvatarPicker}
                onChangeCover={() => setCoverEditorOpen(true)}
                onCreatePost={() => setProfileComposerOpen(true)}
                onReloadPosts={() => void loadProfilePosts(false, true)}
                onLoadMorePosts={() => void loadProfilePosts(true)}
                onViewFriend={openVisitor}
                onOpenContacts={() => switchTab("contacts")}
                onOpenPost={setActivePostId}
              />
            )}
            {avatarPicker && (
              <ProfileAvatarPicker
                key={session.sessionId}
                username={name}
                avatarUrl={profileMedia?.avatarSet ? profileAssetUrl(name, 'avatar', profileMedia.updatedAt) : undefined}
                posts={profilePosts}
                busy={profileBusy !== null || mediaUploading === 'profile'}
                opener={avatarPicker.opener}
                inputRef={avatarFileInputRef}
                onSave={file => updateProfileImage('avatar', file)}
                onClose={() => setAvatarPicker(null)}
              />
            )}
            {coverEditorOpen && (
              <GroupAvatarEditor
                target={{
                  name: profileMedia?.displayName || session.user.displayName || name,
                  kind: 'cover',
                  avatarUrl: profileMedia?.coverSet ? profileAssetUrl(name, 'cover', profileMedia.updatedAt) : undefined,
                }}
                busy={profileBusy !== null || mediaUploading === 'profile'}
                onSave={(_target, file) => updateProfileImage('cover', file)}
                onClose={() => setCoverEditorOpen(false)}
              />
            )}
          </>
  );
}
