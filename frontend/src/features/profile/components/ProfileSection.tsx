import ProfileJourney from './ProfileJourney'
import ProfileJourneyLine, { ProfileJourneyFilter } from './ProfileJourneyLine'
import ProfileTravelStats from './ProfileTravelStats'
import ProfileNextPoll from './ProfileNextPoll'
import ProfileTravelManager from './ProfileTravelManager'
import { useProfileJourney } from '../hooks/useProfileJourney'
import { useTravelSocial } from '../hooks/useTravelSocial'
import { useTravelPassport } from '../hooks/useTravelPassport'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Link } from "react-router-dom";
import { StoryHighlights } from '../../feed'
import { SettingsWorkspace } from "../../settings";
import { PencilLine, Download, LogOut, ChevronDown, ChevronRight, Volume2, ArrowLeft, Settings, Images, RefreshCw, Camera, Plus, Ellipsis, Menu, Search } from "lucide-react";
import { BlockedUsersPanel, type FriendConnection } from "../../contacts";
import PostComposerLauncher from "@/shared/ui/PostComposerLauncher";
import ProfileFriendsPreview from "./ProfileFriendsPreview";
import { useProfileFriends } from "../hooks/useProfileFriends";
import { isDesktopBuild } from "../../../platform/desktop";
import { AccountSessionsPanel } from "../../auth";
import UserAvatar, { avatarTone, profileAssetUrl } from "../../../shared/ui/UserAvatar";
import { Button } from "@/shared/ui/button";
import { CoverHeader, CoverHeaderAction, COVER_HEADER_OFFSET } from "@/shared/ui/CoverHeader";
import UiIcon from "../../../shared/ui/UiIcon";
import ProfileNote from "./ProfileNote";
import ProfileAvatarMenu from "./ProfileAvatarMenu";
import ProfileAvatarPicker from "./ProfileAvatarPicker";
import ProfileHero from "./ProfileHero";
import { MobileProfileMenu, MobileProfilePrivacy, MobileProfileScreen, isMobileProfileEdit, type MobileProfileSettingsView } from "./MobileProfileSettings";
import MobileProfileEditor, { confirmMobileProfileExit, mobileProfileDirty, type MobileProfileEditorProps } from "./MobileProfileEditor";
import ProfileDetailsCard from "./ProfileDetailsCard";
import ProfileMediaGallery from "./ProfileMediaGallery";
import { selectProfileMedia } from "../utils/profileMedia";
import { ProfileMobileTabs } from "./ProfileTabs";
import { useProfileContentTabs } from "./profileContentTabs";
import ProfileTimelineSkeleton from "./ProfileTimelineSkeleton";
import { profileAboutCardClass, profileAsideClass, profileCoverActionClass, profileCoverActionWrapClass } from "./profilePageStyles";
import { cn } from "@/shared/lib/utils";
import { userLabel } from "../../../shared/utils/userLabel";
import MediaAttachmentsView from "../../../shared/ui/MediaAttachmentsView";
import { SocoEmptyState, SocoTextAction } from "../../../shared/ui/SocoUI";
import type { ManagedAccountSession } from "../../auth";
import { type Post } from "../../feed";
import type { UserPrivacy, ProfileMediaState } from "../types";
import { type Session } from "../../../shared/types/session";
import { useState, type SetStateAction } from "react";
import { useProfileTabRoute } from "../hooks/useProfileTabRoute";
import type { Tab } from "../../../shared/types/navigation";
import { UI_MESSAGES } from "../../i18n";
import type { LanguageOption } from "../../i18n";
import type { Dispatch, RefObject, ReactNode, CSSProperties } from "react";

export type ProfileSectionProps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  appLocale: string;
  autoTranslate: boolean;
  avatarFileInputRef: RefObject<HTMLInputElement | null>;
  blockedBusy: boolean;
  blockedError: string;
  blockedOpen: boolean;
  blockedUsers: { id: number; username: string; displayName: string; }[];
  changeAppLocale: (nextLocale: string) => Promise<void>;
  changeAutoTranslate: (next: boolean) => void;
  changeTargetLanguage: (next: string) => void;
  closeProfileTimeline: () => void;
  coverFileInputRef: RefObject<HTMLInputElement | null>;
  desktopProfileSettings: boolean;
  fetchAccountSessions: () => Promise<void>;
  installApp: () => Promise<void>;
  isProfileDesktop: boolean;
  isStandalone: boolean;
  loadBlockedUsers: () => Promise<void>;
  loadProfilePosts: (more?: boolean, force?: boolean) => Promise<void>;
  localePickerOpen: boolean;
  localeSearch: string;
  logout: (revoke?: boolean, clearStorage?: boolean) => void;
  managedSessions: ManagedAccountSession[];
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  messageSoundEnabled: boolean;
  name: string;
  onCreateStory: () => void;
  onViewStory?: () => void;
  onOpenPost: (postId: number) => void;
  nativeNotifications: { enabled: boolean; toggle: () => void; warning: string; };
  pendingPost: Post | null;
  postText: string;
  previewMessageSound: () => Promise<void>;
  privacy: UserPrivacy | null;
  privacyBusy: boolean;
  privacyError: string;
  privacyLoading: boolean;
  profileBusy: "avatar" | "cover" | null;
  profileHasMore: boolean;
  profileHeadingRef: RefObject<HTMLHeadingElement | null>;
  friendCount: number;
  friends: FriendConnection[];
  onViewFriend: (username: string) => void;
  onCreateMediaPost: (files: File[]) => void;
  onCheckIn: () => void;
  storyBusy?: boolean;
  profileIdentityForm: ReactNode;
  mobileEditor: Omit<MobileProfileEditorProps, "onChangeAvatar" | "onChangeCover">;
  settingsView: MobileProfileSettingsView;
  setSettingsView: (view: MobileProfileSettingsView) => void;
  onProfileQr: () => void;
  onSavedPosts: () => void;
  profileIdentityRef: RefObject<HTMLButtonElement | null>;
  profileMedia: ProfileMediaState | null;
  profilePosts: Post[];
  profilePostsBusy: boolean;
  profilePostsError: string;
  profilePrivacyControls: ReactNode;
  profileTimelineOpen: boolean;
  pushBusy: boolean;
  pushEnabled: boolean;
  renderPosts: (items: Post[], showSave?: boolean, onOpen?: (id: number) => void, layout?: "classic" | "thread") => ReactNode[];
  revokeAccountSessions: (sessionID?: string) => Promise<void>;
  savePrivacy: (next: UserPrivacy) => Promise<void>;
  selectedAppLanguage: LanguageOption;
  selectedLanguage: LanguageOption;
  sendTestPush: (silent?: boolean, force?: boolean) => Promise<boolean>;
  session: Session;
  sessionsBusy: boolean;
  sessionsError: string;
  sessionsOpen: boolean;
  setBlockedOpen: Dispatch<SetStateAction<boolean>>;
  setDesktopProfileSettings: Dispatch<SetStateAction<boolean>>;
  setGlobalSearch: Dispatch<SetStateAction<string>>;
  setLocalePickerOpen: Dispatch<SetStateAction<boolean>>;
  setLocaleSearch: Dispatch<SetStateAction<string>>;
  setPrivacyRetry: Dispatch<SetStateAction<number>>;
  setProfileComposerOpen: Dispatch<SetStateAction<boolean>>;
  setProfileEditorOpen: Dispatch<SetStateAction<boolean>>;
  setProfileTimelineOpen: Dispatch<SetStateAction<boolean>>;
  setSessionsOpen: Dispatch<SetStateAction<boolean>>;
  setTranslationPickerOpen: Dispatch<SetStateAction<boolean>>;
  setTranslationSettingsSearch: Dispatch<SetStateAction<string>>;
  switchTab: (nextTab: Tab) => void;
  t: (key: keyof typeof UI_MESSAGES) => string;
  targetLanguage: string;
  toggleMessageSound: () => void;
  togglePush: () => Promise<void>;
  translationPickerOpen: boolean;
  translationSettingsSearch: string;
  uiLocaleLoading: boolean;
  unblockContact: (userId: number) => Promise<void>;
  updateProfileImage: (kind: "avatar" | "cover", file?: File | null) => Promise<boolean>;
  visibleLocaleOptions: LanguageOption[];
  visibleProfilePosts: Post[];
  visibleTranslationSettingsOptions: LanguageOption[];
};

export default function ProfileSection({
  apiFetch,
  appLocale,
  autoTranslate,
  avatarFileInputRef,
  blockedBusy,
  blockedError,
  blockedOpen,
  blockedUsers,
  changeAppLocale,
  changeAutoTranslate,
  changeTargetLanguage,
  closeProfileTimeline,
  coverFileInputRef,
  desktopProfileSettings,
  fetchAccountSessions,
  installApp,
  isProfileDesktop,
  isStandalone,
  loadBlockedUsers,
  loadProfilePosts,
  localePickerOpen,
  localeSearch,
  logout,
  managedSessions,
  mediaUploading,
  messageSoundEnabled,
  name,
  onCreateStory,
  onViewStory,
  onOpenPost,
  nativeNotifications,
  pendingPost,
  postText,
  previewMessageSound,
  privacy,
  privacyBusy,
  privacyError,
  privacyLoading,
  profileBusy,
  profileHasMore,
  profileHeadingRef,
  friendCount,
  friends,
  onViewFriend,
  onCreateMediaPost,
  onCheckIn,
  storyBusy = false,
  profileIdentityForm,
  mobileEditor,
  settingsView,
  setSettingsView,
  onProfileQr,
  onSavedPosts,
  profileIdentityRef,
  profileMedia,
  profilePosts,
  profilePostsBusy,
  profilePostsError,
  profilePrivacyControls,
  profileTimelineOpen,
  pushBusy,
  pushEnabled,
  renderPosts,
  revokeAccountSessions,
  savePrivacy,
  selectedAppLanguage,
  selectedLanguage,
  sendTestPush,
  session,
  sessionsBusy,
  sessionsError,
  sessionsOpen,
  setBlockedOpen,
  setDesktopProfileSettings,
  setGlobalSearch,
  setLocalePickerOpen,
  setLocaleSearch,
  setPrivacyRetry,
  setProfileComposerOpen,
  setProfileEditorOpen,
  setProfileTimelineOpen,
  setSessionsOpen,
  setTranslationPickerOpen,
  setTranslationSettingsSearch,
  switchTab,
  t,
  targetLanguage,
  toggleMessageSound,
  togglePush,
  translationPickerOpen,
  translationSettingsSearch,
  uiLocaleLoading,
  unblockContact,
  updateProfileImage,
  visibleLocaleOptions,
  visibleProfilePosts,
  visibleTranslationSettingsOptions,
}: ProfileSectionProps) {
  const trUi = useUiTranslation()

  const [avatarPicker, setAvatarPicker] = useState<{ opener: HTMLButtonElement | null } | null>(null);
  const openAvatarPicker = (opener: HTMLButtonElement | null) => setAvatarPicker({ opener });
  const displayName = userLabel(profileMedia?.displayName || session.user.displayName, name);
  const [timelineView, setTimelineView] = useProfileTabRoute(name);
  const mobileTabs = useProfileContentTabs({ travel: 'owner', about: true, friends: true });
  const mobileTimeline = profileTimelineOpen && !isProfileDesktop;
  const passport = useTravelPassport({ request: apiFetch, username: name, sessionKey: session.sessionId, owner: true, enabled: mobileTimeline, revision: JSON.stringify((profilePosts ?? []).map(post => [post.id, post.visibility, post.content, post.publishLocation])) });
  const social = useTravelSocial({ request: apiFetch, username: null, sessionKey: session.sessionId, enabled: mobileTimeline });
  const journey = useProfileJourney({ request: apiFetch, username: name, sessionKey: session.sessionId, owner: true, passport, posts: profilePosts, enabled: mobileTimeline });
  const profileFriends = useProfileFriends({ apiFetch, enabled: !isProfileDesktop, initialFriends: friends, sessionId: session.sessionId });
  const mediaSelected = mobileTimeline && (timelineView === "image" || timelineView === "video");
  const activeSettings = mobileTimeline ? settingsView : null;
  const editingProfile = isMobileProfileEdit(activeSettings);
  const openEdit = (fromMenu: boolean) => setSettingsView(fromMenu ? "edit-from-menu" : "edit");
  const backSettings = () => {
    if (editingProfile) {
      if (mobileEditor.saving || !confirmMobileProfileExit(mobileProfileDirty(mobileEditor))) return;
      mobileEditor.onDiscard();
      setSettingsView(activeSettings === "edit-from-menu" ? "menu" : null);
    } else setSettingsView(activeSettings === "menu" ? null : "menu");
  };
  const coverLabel = profileMedia?.coverSet ? t("profile.changeCover") : t("profile.addCover");
  return (
      <div
            className={`simple-view profile-view ${profileTimelineOpen ? "personal-timeline-view" : ""} ${mobileTimeline ? `${activeSettings ? "" : "profile-mobile-surface"} profile-mobile-timeline font-[family-name:var(--soco-font-sans)] text-foreground` : ""} ${isProfileDesktop && desktopProfileSettings ? "settings-workspace-open" : ""}`}
          >
            {isProfileDesktop && desktopProfileSettings && (
              <SettingsWorkspace
                t={t}
                privacy={privacy}
                privacyLoading={privacyLoading}
                privacyBusy={privacyBusy}
                privacyError={privacyError}
                onPrivacyRetry={() => setPrivacyRetry((value) => value + 1)}
                onSavePrivacy={savePrivacy}
                account={
                  <div className="settings-workspace-account grid gap-3">
                    <div className="grid gap-1.75 rounded-ui-md bg-surface-input p-4.5">
                      <strong className="text-ui-subtitle text-foreground">{profileMedia?.displayName || session.user.displayName || name}</strong>
                      <span className="text-ui-caption text-muted-foreground wrap-anywhere">@{session.user.username}</span>
                      <span className="text-ui-caption text-muted-foreground wrap-anywhere">{session.user.email}</span>
                    </div>
                    <Button variant="secondary" size="sm" className="settings-workspace-action justify-self-start gap-1.75 px-4.25 text-primary" onClick={() => {
                      setDesktopProfileSettings(false);
                      setProfileEditorOpen(true);
                    }}>
                      <PencilLine size={16} aria-hidden="true" /> <span className="text-[0.6875rem] font-bold">{t("settings.editProfile")}</span>
                    </Button>
                    {!isStandalone && (
                      <Button variant="secondary" size="sm" className="settings-workspace-action justify-self-start gap-1.75 px-4.25 text-primary" onClick={() => void installApp()}>
                        <Download size={16} aria-hidden="true" /> <span className="text-[0.6875rem] font-bold">{t("profile.install")}</span>
                      </Button>
                    )}
                    <Button variant="secondary" size="sm" className="settings-workspace-action justify-self-start gap-1.75 px-4.25 text-primary" onClick={() => logout()}>
                      <LogOut size={16} aria-hidden="true" /> <span className="text-[0.6875rem] font-bold">{t("profile.logout")}</span>
                    </Button>
                  </div>
                }
                security={
                  <div className="settings-card">
                    <BlockedUsersPanel
                      blockedBusy={blockedBusy}
                      blockedOpen={blockedOpen}
                      setBlockedOpen={setBlockedOpen}
                      loadBlockedUsers={loadBlockedUsers}
                      blockedError={blockedError}
                      blockedUsers={blockedUsers}
                      unblockContact={unblockContact}
                    />
                  </div>
                }
                notifications={
                  <div className="settings-card">
                    <div className="settings-row">
                      <div>
                        <strong>{isDesktopBuild ? t("settings.desktopNotifications") : t("profile.notifications")}</strong>
                        <small>{isDesktopBuild
                          ? t("settings.desktopNotificationsHint")
                          : t("profile.notificationsHint")}</small>
                      </div>
                      <button type="button" role="switch"
                        className={"switch-button" + ((isDesktopBuild ? nativeNotifications.enabled : pushEnabled) ? " on" : "")}
                        aria-checked={isDesktopBuild ? nativeNotifications.enabled : pushEnabled}
                        aria-label={isDesktopBuild ? t("settings.desktopNotifications") : t("profile.notifications")}
                        disabled={!isDesktopBuild && pushBusy}
                        onClick={() => isDesktopBuild ? nativeNotifications.toggle() : void togglePush()}
                      ><span /></button>
                    </div>
                    {isDesktopBuild && nativeNotifications.warning && (
                      <div className="settings-row" role="status"><small>{nativeNotifications.warning}</small></div>
                    )}
                    {!isDesktopBuild && (
                      <div className="settings-row">
                        <div><strong>{t("profile.testNotification")}</strong><small>{t("profile.testNotificationHint")}</small></div>
                        <button type="button" className="settings-action"
                          disabled={pushBusy || !pushEnabled} onClick={() => void sendTestPush()}>
                          {t("common.test")}
                        </button>
                      </div>
                    )}
                  </div>
                }
                language={
                  <div className="settings-card">
                    <button type="button" className="settings-row settings-row-button app-locale-row"
                      onClick={() => { setLocaleSearch(""); setLocalePickerOpen(true); }}>
                      <div><strong>{t("profile.appLanguage")}</strong><small>{t("profile.appLanguageHint")}</small></div>
                      <span className="settings-current-locale">
                        <span>{appLocale === "auto" ? t("common.auto") : selectedAppLanguage?.localizedLanguage}</span>
                        <ChevronDown size={16} aria-hidden="true" />
                      </span>
                    </button>
                    <div className="settings-row">
                      <div><strong>{t("profile.autoTranslate")}</strong></div>
                      <button type="button" role="switch" aria-checked={autoTranslate}
                        aria-label={t("profile.autoTranslate")}
                        className={"switch-button" + (autoTranslate ? " on" : "")}
                        onClick={() => changeAutoTranslate(!autoTranslate)}><span /></button>
                    </div>
                    <button type="button" className="settings-row settings-row-button translation-locale-row"
                      onClick={() => { setTranslationSettingsSearch(""); setTranslationPickerOpen(true); }}>
                      <div><strong>{t("profile.translationLanguage")}</strong><small>{t("profile.translationLanguageHint")}</small></div>
                      <span className="settings-current-locale">
                        <span>{selectedLanguage?.localizedLanguage || targetLanguage.toUpperCase()}</span>
                        <ChevronDown size={16} aria-hidden="true" />
                      </span>
                    </button>
                  </div>
                }
                messages={
                  <div className="settings-card">
                    <div className="settings-row message-sound-row">
                      <div><strong>{t("profile.messageSound")}</strong><small>{t("profile.messageSoundHint")}</small></div>
                      <button type="button" role="switch" aria-checked={messageSoundEnabled}
                        aria-label={t("profile.messageSound")}
                        className={"switch-button" + (messageSoundEnabled ? " on" : "")}
                        onClick={toggleMessageSound}><span /></button>
                    </div>
                    {messageSoundEnabled && (
                      <div className="settings-row message-sound-preview-row">
                        <div><strong>{t("profile.soundPreview")}</strong><small>{t("profile.soundPreviewHint")}</small></div>
                        <button type="button" className="settings-action message-sound-preview-button"
                          onClick={() => void previewMessageSound()}>
                          <Volume2 size={17} aria-hidden="true" /> {t("profile.soundPreview")}
                        </button>
                      </div>
                    )}
                  </div>
                }
                appearance={
                  <p className="settings-workspace-empty-note m-0 rounded-ui-md bg-surface-input p-4.5 text-ui-caption leading-[1.7] text-muted-foreground">
                    {t("settings.appearanceNote")}
                  </p>
                }
                storage={
                  <div className="settings-workspace-account grid gap-3">
                    <p className="settings-workspace-empty-note m-0 rounded-ui-md bg-surface-input p-4.5 text-ui-caption leading-[1.7] text-muted-foreground">
                      {t("settings.storageNote")}
                    </p>
                    <Button variant="secondary" size="sm" className="settings-workspace-action justify-self-start gap-1.75 px-4.25 text-primary" onClick={() => switchTab("chat")}>
                      <span className="text-[0.6875rem] font-bold">{t("settings.openChat")}</span>
                    </Button>
                  </div>
                }
                devices={
                  <div className="settings-card">
                    <AccountSessionsPanel
                      sessionsBusy={sessionsBusy}
                      canManageSessions={isDesktopBuild || Boolean(session.refreshToken)}
                      sessionsOpen={sessionsOpen}
                      setSessionsOpen={setSessionsOpen}
                      fetchAccountSessions={fetchAccountSessions}
                      sessionsError={sessionsError}
                      managedSessions={managedSessions}
                      revokeAccountSessions={revokeAccountSessions}
                    />
                  </div>
                }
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

            {profileTimelineOpen && !mobileTimeline && (
              <header className="personal-timeline-header profile-page-toolbar [&>button]:shrink-0 flex items-center gap-2.5 py-3 mx-auto box-border w-[calc(100%-1.5rem)] max-w-215 shrink-0">
                <button
                  type="button"
                  className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-1.75 border border-solid border-border bg-card px-3.25 py-2.5 text-primary overlay-compact:px-2.5"
                  onClick={closeProfileTimeline}
                  aria-label={trUi("profile.backProfile")}
                >
                  <ArrowLeft size={20} />
                </button>
                <h2 ref={profileHeadingRef} tabIndex={-1} className="m-0 flex-1 text-[length:var(--text-lg)] font-bold text-foreground outline-none">{trUi("profile.profile")}</h2>
                {mobileTimeline ? <button
                  type="button"
                  className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-1.75 border border-solid border-border bg-card px-3.25 py-2.5 text-primary overlay-compact:px-2.5"
                  onClick={closeProfileTimeline}
                  aria-label={trUi("common.settings")}
                >
                  <Settings size={18} aria-hidden="true" />
                </button> : <button
                  type="button"
                  className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-1.75 border border-solid border-border bg-card px-3.25 py-2.5 text-primary overlay-compact:px-2.5"
                  onClick={() => setProfileEditorOpen(true)}
                >
                  <Settings size={18} />
                  <span>{trUi("common.editLabel")}</span>
                </button>}
              </header>
            )}
            {activeSettings ? (
              <MobileProfileScreen title={activeSettings === "menu" ? trUi("profile.profileSettings") : editingProfile ? trUi("profile.editPersonal") : activeSettings === "privacy" ? trUi("profile.visibility") : trUi("contacts.blockedUsers")} onBack={backSettings} backDisabled={editingProfile && mobileEditor.saving}>
                {activeSettings === "menu" && <MobileProfileMenu username={name} displayName={displayName} friendCount={friendCount} onEdit={() => openEdit(true)} onQr={onProfileQr} onPrivacy={() => setSettingsView("privacy")} onBlocked={() => { setSettingsView("blocked"); void loadBlockedUsers(); }} onSaved={() => { setSettingsView(null); onSavedPosts(); }} />}
                {editingProfile && <MobileProfileEditor {...mobileEditor} onChangeAvatar={openAvatarPicker} onChangeCover={() => coverFileInputRef.current?.click()} />}
                {activeSettings === "privacy" && <MobileProfilePrivacy privacy={privacy} loading={privacyLoading} busy={privacyBusy} error={privacyError} onRetry={() => setPrivacyRetry(value => value + 1)} onSave={savePrivacy} />}
                {activeSettings === "blocked" && <section className="rounded-ui-lg bg-card p-ui-3"><BlockedUsersPanel blockedBusy={blockedBusy} blockedOpen={blockedOpen} setBlockedOpen={setBlockedOpen} loadBlockedUsers={loadBlockedUsers} blockedError={blockedError} blockedUsers={blockedUsers} unblockContact={unblockContact} />{blockedBusy && <p role="status">{trUi("common.loading")}</p>}</section>}
              </MobileProfileScreen>
            ) : <>
            {mobileTimeline && (
                <CoverHeader label={trUi("common.ui.profileNavigation")}
                  leading={<CoverHeaderAction label={trUi("common.ui.accountMenu")} onClick={closeProfileTimeline}><Menu size={24} aria-hidden="true" /></CoverHeaderAction>}
                >
                  <CoverHeaderAction label={trUi("profile.editPersonal")} onClick={() => openEdit(false)}><PencilLine size={24} aria-hidden="true" /></CoverHeaderAction>
                  <CoverHeaderAction label={trUi("common.search")} asChild><Link to="/search"><Search size={24} aria-hidden="true" /></Link></CoverHeaderAction>
                  <CoverHeaderAction label={trUi("profile.profileSettings")} onClick={() => setSettingsView("menu")}><Ellipsis size={25} className="rounded-full border-2 border-current p-0.5" aria-hidden="true" /></CoverHeaderAction>
                </CoverHeader>
            )}
            <ProfileHero username={name}
              compact={!profileTimelineOpen && !isProfileDesktop}
              centered={mobileTimeline}
              bio={mobileTimeline ? profileMedia?.bio : undefined}
              headingRef={mobileTimeline ? profileHeadingRef : undefined}
              displayName={displayName}
              city={profileMedia?.city} workplace={profileMedia?.workplace} school={profileMedia?.school}
              friendCount={friendCount}
              stats={mobileTimeline ? <ProfileTravelStats passport={passport.data} tripCount={journey.tripCount} friendCount={friendCount} stacked /> : undefined}
              coverUrl={profileMedia?.coverSet ? profileAssetUrl(name, "cover", profileMedia.updatedAt) : undefined}
              fallbackCoverTone={isProfileDesktop ? undefined : avatarTone(displayName)}
              coverAction={<span className={mobileTimeline ? "contents" : profileCoverActionWrapClass}><button type="button" className={mobileTimeline ? "absolute right-4 bottom-9 z-20 grid size-control-touch place-items-center rounded-ui-md border-0 bg-black/60 text-white disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white" : cn(profileCoverActionClass, !profileTimelineOpen && !isProfileDesktop && 'app-mobile:top-1.5 app-mobile:right-2.5 app-mobile:bottom-auto app-mobile:min-h-11 app-mobile:px-2.25')}
                aria-label={coverLabel} title={coverLabel}
                disabled={profileBusy !== null || mediaUploading === "profile"}
                onClick={() => coverFileInputRef.current?.click()}>
                {mobileTimeline ? <Camera size={19} aria-hidden="true" /> : <><UiIcon name="photo" size={17} />{coverLabel}</>}
              </button></span>}
              note={<ProfileNote key={session.sessionId + ":profile-note"} username={name} displayName={displayName} owner request={apiFetch} />}
              avatar={<ProfileAvatarMenu username={name} displayName={displayName}
                  avatarClassName={mobileTimeline ? "profile-own-mobile-avatar size-full rounded-full text-5xl font-bold" : "profile-page-avatar rounded-full"} cameraBadge={mobileTimeline} avatarSet={Boolean(profileMedia?.avatarSet)}
                  avatarVersion={profileMedia?.updatedAt} editBusy={profileBusy !== null || mediaUploading === "profile"}
                  onChangeAvatar={openAvatarPicker} onViewStory={onViewStory} />}
              actions={mobileTimeline ? (
                <span className="contents text-ui-body font-bold">
                  <Button size="lg" className="profile-mobile-hero-action profile-mobile-create min-h-control-touch min-w-0 gap-ui-1 whitespace-normal px-ui-2" onClick={onCreateStory}>
                    <Plus size={17} aria-hidden="true" />{trUi("feed.createStoryAlt")}</Button>
                  <Button size="lg" variant="secondary" className="profile-mobile-hero-action profile-mobile-edit min-h-control-touch min-w-0 gap-ui-1 whitespace-normal px-ui-2" onClick={() => openEdit(false)}>
                    <PencilLine size={17} aria-hidden="true" />{trUi("profile.editProfile")}</Button>
                </span>
              ) : !profileTimelineOpen && (
                <>
                  <small className="profile-page-overview-email text-ui-label text-muted-foreground app-mobile:min-w-0 app-mobile:overflow-hidden app-mobile:text-ellipsis app-mobile:whitespace-nowrap" title={session.user.email}>
                    {session.user.email}
                  </small>
                  <Button ref={profileIdentityRef} variant="ghost" size="lg" className="gap-1 px-2 text-primary"
                    aria-label={trUi("profile.openProfile")} onClick={() => {
                      setTimelineView("posts");
                      setProfileTimelineOpen(true);
                      setGlobalSearch("");
                    }}>{trUi("profile.viewProfile") + ' '}<ChevronRight size={16} aria-hidden="true" />
                  </Button>
                </>
              )} />

            {!profileTimelineOpen && !isProfileDesktop && <div className="grid min-w-0 gap-ui-6 px-ui-4 py-ui-3">
              <ProfileFriendsPreview friends={profileFriends.friends} loading={profileFriends.loading} error={profileFriends.error}
                onRetry={() => void profileFriends.reload()} onViewFriend={onViewFriend} onViewAll={() => switchTab("contacts")} />
            </div>}

            {mobileTimeline && <ProfileJourneyLine owner newestFirst journey={journey} social={social} className="px-ui-4" onOpenTravel={() => setTimelineView("travel")} onSelect={() => setTimelineView("posts")} onCheckIn={onCheckIn} />}
            {mobileTimeline && (
              <div className="sticky top-[var(--cover-header-offset)] z-20 w-full shrink-0" style={{ "--cover-header-offset": COVER_HEADER_OFFSET } as CSSProperties}>
                <ProfileMobileTabs tabs={mobileTabs} active={timelineView} onChange={tab => {
                  if (tab !== "places") setTimelineView(tab)
                }} className="relative top-auto z-auto"
                  action={<Button variant="ghost" size="icon" className="profile-mobile-settings size-control-touch shrink-0 text-muted-foreground [&.profile-mobile-settings]:rounded-full" aria-label={trUi("common.settings")} onClick={closeProfileTimeline}><Settings size={20} aria-hidden="true" /></Button>} />
              </div>
            )}

            {mobileTimeline && timelineView === "about" ? (
              <section className="grid min-w-0 gap-ui-4 px-ui-4 py-ui-3" aria-label={trUi("common.about")}>
                <ProfileDetailsCard username={name} bio={profileMedia?.bio} city={profileMedia?.city}
                  workplace={profileMedia?.workplace} school={profileMedia?.school} grouped
                  hasPrivateEmail={Boolean(session.user.email)} onEdit={() => openEdit(false)} />
              </section>
            ) : mobileTimeline && timelineView === "friends" ? (
              <div className="grid min-w-0 gap-ui-4 px-ui-4 py-ui-3">
                <ProfileFriendsPreview friends={profileFriends.friends} loading={profileFriends.loading} error={profileFriends.error}
                  onRetry={() => void profileFriends.reload()} onViewFriend={onViewFriend} onViewAll={() => switchTab("contacts")} />
                <Button variant="outline" onClick={() => switchTab("contacts")}>{trUi("profile.allFriends")}</Button>
              </div>
            ) : mediaSelected ? (
              <section className="personal-timeline-content profile-mobile-media mx-auto box-border grid w-full max-w-215 min-w-0 shrink-0 gap-3 px-ui-4 pt-4.5 [&>button]:justify-self-center" aria-label={trUi(timelineView === "image" ? "common.photos" : "common.ui.video")}>
                {profilePostsError && <p role="alert">{profilePostsError}{" "}
                  <Button variant="outline" onClick={() => void loadProfilePosts(false, true)}>{trUi("common.retry")}</Button></p>}
                <ProfileMediaGallery
                  items={selectProfileMedia(profilePosts, timelineView === "video" ? "video" : "image")}
                   emptyText={trUi(timelineView === "image" ? "profile.noLoadedPhotos" : "profile.noLoadedVideos")}
                  postsBusy={profilePostsBusy} onOpenPost={onOpenPost} onCreatePost={() => setProfileComposerOpen(true)} />
                {profileHasMore && <Button variant="outline" disabled={profilePostsBusy}
                  onClick={() => void loadProfilePosts(true)}>{trUi("profile.olderPosts")}</Button>}
              </section>
            ) : mobileTimeline && timelineView === "travel" ? (
              <div className="min-w-0 px-ui-4 pt-ui-3 pb-24">
                <ProfileJourney key={session.sessionId+":"+name} owner sessionKey={session.sessionId} request={apiFetch} username={name} passport={passport} feed={{showMap:false,posts:profilePosts,busy:profilePostsBusy,error:profilePostsError,more:profileHasMore,onRetry:()=>void loadProfilePosts(false,true),onMore:()=>void loadProfilePosts(true),onOpen:post=>onOpenPost(post.id)}}/>
              </div>
            ) : profileTimelineOpen ? (
              <section
                className={cn("personal-timeline-content mx-auto box-border min-w-0 shrink-0", mobileTimeline ? "profile-mobile-posts w-full max-w-none px-ui-4 pt-ui-3" : "w-[calc(100%-1.5rem)] max-w-215 pt-4.5")}
                aria-label={trUi("common.ui.personalTimeline")}
              >
                <div className={mobileTimeline ? "grid min-w-0 gap-ui-6 pb-ui-4" : `${profileAsideClass} app-mobile:mb-4`}>
                  <ProfileDetailsCard username={name} bio={mobileTimeline ? undefined : profileMedia?.bio} city={profileMedia?.city}
                    workplace={profileMedia?.workplace} school={profileMedia?.school} iconEdit={mobileTimeline}
                    hasPrivateEmail={Boolean(session.user.email)} onEdit={() => mobileTimeline ? openEdit(false) : setProfileEditorOpen(true)} />
                  {mobileTimeline && <ProfileFriendsPreview friends={profileFriends.friends} loading={profileFriends.loading} error={profileFriends.error}
                    onRetry={() => void profileFriends.reload()} onViewFriend={onViewFriend} onViewAll={() => switchTab("contacts")} />}
                  <StoryHighlights onCreateStory={onCreateStory} key={session.sessionId + ":" + name} request={apiFetch} username={name} className={mobileTimeline ? undefined : profileAboutCardClass} owner mobileProfile={mobileTimeline} />
                  {mobileTimeline && <ProfileNextPoll social={social} createTrip={destination => <ProfileTravelManager createOnOpen destination={destination} request={apiFetch} username={name} sessionKey={session.sessionId} passport={passport} />} />}
                </div>
                {mobileTimeline ? (
                  <div className="profile-mobile-full-bleed -mx-ui-4 w-[calc(100%+2*var(--soco-space-4))] max-w-none min-w-0">
                  <PostComposerLauncher flushOnMobile username={name} displayName={displayName}
                    hasDraft={Boolean(postText.trim())}
                    onCreatePost={() => setProfileComposerOpen(true)} onCreateMediaPost={onCreateMediaPost}
                    onCreateStory={onCreateStory} onCheckIn={onCheckIn} pending={!!pendingPost || mediaUploading === "feed"} storyBusy={storyBusy} />
                  </div>
                ) : (
                <div className="profile-post-launcher flex items-center gap-3 rounded-ui-lg border border-solid border-border bg-card p-4">
                  <UserAvatar
                    username={name}
                    name={userLabel(
                      profileMedia?.displayName || session.user.displayName,
                      name,
                    )}
                    className="avatar self-avatar"
                  />
                  <button
                    type="button"
                    className="min-h-11.5 min-w-0 flex-1 cursor-pointer rounded-3xl border-0 bg-background px-4 py-3 text-left text-muted-foreground"
                    onClick={() => setProfileComposerOpen(true)}
                  >
                    {postText.trim()
                      ? trUi("profile.continueDraft")
                      : trUi("feed.whatThinking")}
                  </button>
                  <button
                    type="button"
                    className="profile-post-photo min-h-11.5 w-11 flex-none cursor-pointer rounded-3xl border-0 bg-transparent p-2.5 text-(--soco-teal)"
                    aria-label={trUi("common.ui.createMediaPost")}
                    onClick={() => setProfileComposerOpen(true)}
                  >
                    <Images size={23} />
                  </button>
                </div>
                )}

                {!mobileTimeline && (
                <div className="personal-timeline-label flex items-center justify-between gap-3 pt-4 pb-1">
                  <h2 className="m-0 text-ui-section text-(--soco-navy)">{trUi("profile.timeline")}</h2>
                  <button
                    type="button"
                    className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-1.75 border border-solid border-border bg-card px-3.25 py-2.5 text-primary overlay-compact:px-2.5"
                    aria-label={trUi("common.ui.reloadTimeline")}
                    disabled={profilePostsBusy || !!pendingPost}
                    onClick={() => void loadProfilePosts(false, true)}
                  >
                    <RefreshCw size={18} />
                  </button>
                </div>
                )}
                {profilePostsError && (
                  <div className="personal-timeline-error rounded-ui-md border border-solid border-border bg-card p-3" role="alert">
                    <p className="mt-0">{profilePostsError}</p>
                    <button
                      type="button"
                      className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-1.75 border border-solid border-border bg-card px-3.25 py-2.5 text-primary overlay-compact:px-2.5"
                      disabled={profilePostsBusy}
                      onClick={() =>
                        void loadProfilePosts(profilePosts.length > 0, true)
                      }
                    >{trUi("common.retry")}</button>
                  </div>
                )}

                {mobileTimeline && <div className="-mx-ui-4"><ProfileJourneyFilter journey={journey} empty={!profilePostsBusy && !profilePosts.some(post => journey.keep?.(post))} /></div>}
                {profilePostsBusy && !profilePostsError && profilePosts.length === 0 && !pendingPost && <ProfileTimelineSkeleton />}
                <div className={mobileTimeline ? "profile-mobile-full-bleed -mx-ui-4 w-[calc(100%+2*var(--soco-space-4))] max-w-none flex flex-col gap-0.5 border-x-0 border-t-8 border-b-0 border-solid border-background pt-2.5 pb-2" : "feed zalo-feed profile-timeline-legacy-feed pt-2.5 app-mobile:-mx-ui-3 app-mobile:w-[calc(100%+2*var(--soco-space-3))]"}>
                  {pendingPost && (
                    <article
                      className="outgoing-preview mb-3.5 grid grid-cols-[42px_minmax(0,1fr)] gap-2.5 overflow-hidden rounded-ui-xl border border-border bg-card px-3 pt-3.5 pb-3 text-foreground shadow-[0_4px_22px_rgba(38,61,120,0.043)]"
                      aria-busy="true"
                    >
                      <UserAvatar
                        username={name}
                        name={userLabel(
                          profileMedia?.displayName || session.user.displayName,
                          name,
                        )}
                        className="avatar"
                      />
                      <strong className="min-w-0 text-ui-body font-bold text-foreground">{userLabel(profileMedia?.displayName || session.user.displayName, name)}</strong>
                      <p className="col-span-full mt-2.5 mb-1.5 text-ui-body leading-normal whitespace-pre-wrap">{pendingPost.content}</p>
                      <MediaAttachmentsView items={pendingPost.attachments} />
                    </article>
                  )}
                  {renderPosts(mobileTimeline && journey.keep ? visibleProfilePosts.filter(journey.keep) : visibleProfilePosts, false, undefined, "thread")}
                </div>
                {!profilePostsBusy &&
                  !profilePostsError &&
                  profilePosts.length === 0 &&
                  !pendingPost && (
                    <SocoEmptyState
                      title={trUi("common.ui.noProfilePosts")}
                      description={trUi("common.ui.firstProfileMoment")}
                      action={
                        <SocoTextAction
                          onClick={() => setProfileComposerOpen(true)}
                        >{trUi("feed.firstPost")}</SocoTextAction>
                      }
                    />
                  )}
                {profileHasMore && (
                  <button
                    type="button"
                    className="soco-load-more soco-feed-load-more w-full"
                    disabled={profilePostsBusy || !!pendingPost}
                    onClick={() => void loadProfilePosts(true)}
                  >{trUi("profile.olderPosts")}</button>
                )}
              </section>
            ) : (
              <>
                {isProfileDesktop && desktopProfileSettings ? (
                  <section className="profile-editor-settings-entry">
                    <div>
                      <strong>{trUi("profile.profileInfo")}</strong>
                      <p>
                        {trUi("profile.profileInfoHint")}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setDesktopProfileSettings(false);
                        setProfileEditorOpen(true);
                      }}
                    >{trUi("profile.editProfile")}</button>
                  </section>
                ) : (
                  profileIdentityForm
                )}

                <div className="soco-profile-section-label">
                  {trUi("profile.optionsSettings")}
                </div>
                <section className="settings-card">
                  {profilePrivacyControls}
                  <AccountSessionsPanel
                    sessionsBusy={sessionsBusy}
                    canManageSessions={
                      isDesktopBuild || Boolean(session.refreshToken)
                    }
                    sessionsOpen={sessionsOpen}
                    setSessionsOpen={setSessionsOpen}
                    fetchAccountSessions={fetchAccountSessions}
                    sessionsError={sessionsError}
                    managedSessions={managedSessions}
                    revokeAccountSessions={revokeAccountSessions}
                  />
                  <BlockedUsersPanel
                    blockedBusy={blockedBusy}
                    blockedOpen={blockedOpen}
                    setBlockedOpen={setBlockedOpen}
                    loadBlockedUsers={loadBlockedUsers}
                    blockedError={blockedError}
                    blockedUsers={blockedUsers}
                    unblockContact={unblockContact}
                  />
                  <button
                    type="button"
                    className="settings-row settings-row-button app-locale-row"
                    onClick={() => {
                      setLocaleSearch("");
                      setLocalePickerOpen(true);
                    }}
                  >
                    <div>
                      <strong>{t("profile.appLanguage")}</strong>
                      <small>{t("profile.appLanguageHint")}</small>
                    </div>
                    <span className="settings-current-locale">
                      <b aria-hidden="true">
                        {selectedAppLanguage?.flag || "🌐"}
                      </b>
                      <span>
                        {appLocale === "auto"
                          ? t("common.auto")
                          : selectedAppLanguage?.localizedLanguage}
                        {uiLocaleLoading ? " · …" : ""}
                      </span>
                      <i aria-hidden="true">›</i>
                    </span>
                  </button>

                  <div className="settings-row">
                    <div>
                      <strong>
                        {isDesktopBuild
                          ? t("settings.desktopNotifications")
                          : t("profile.notifications")}
                      </strong>
                      <small>
                        {isDesktopBuild
                          ? trUi("profile.desktopNotificationPrivacy")
                          : t("profile.notificationsHint")}
                      </small>
                    </div>
                    <button
                      type="button"
                      className={`switch-button ${(isDesktopBuild ? nativeNotifications.enabled : pushEnabled) ? "on" : ""}`}
                      onClick={() =>
                        isDesktopBuild
                          ? nativeNotifications.toggle()
                          : void togglePush()
                      }
                      disabled={!isDesktopBuild && pushBusy}
                      aria-label={
                        (
                          isDesktopBuild
                            ? nativeNotifications.enabled
                            : pushEnabled
                        )
                          ? trUi("chat.mute")
                          : trUi("common.enableNotice")
                      }
                      role="switch"
                      aria-checked={
                        isDesktopBuild
                          ? nativeNotifications.enabled
                          : pushEnabled
                      }
                    >
                      <span />
                    </button>
                  </div>
                  {isDesktopBuild && nativeNotifications.warning && (
                    <div className="settings-row" role="status">
                      <small>{nativeNotifications.warning}</small>
                    </div>
                  )}
                  <div className="settings-row message-sound-row">
                    <div>
                      <strong>{t("profile.messageSound")}</strong>
                      <small>{t("profile.messageSoundHint")}</small>
                    </div>
                    <button
                      type="button"
                      className={`switch-button ${messageSoundEnabled ? "on" : ""}`}
                      onClick={toggleMessageSound}
                      aria-label={
                        messageSoundEnabled
                          ? t("profile.soundOff")
                          : t("profile.soundOn")
                      }
                      role="switch"
                      aria-checked={messageSoundEnabled}
                    >
                      <span />
                    </button>
                  </div>
                  {messageSoundEnabled && (
                    <div className="settings-row message-sound-preview-row">
                      <div>
                        <strong>{t("profile.soundPreview")}</strong>
                        <small>{t("profile.soundPreviewHint")}</small>
                      </div>
                      <button
                        type="button"
                        className="settings-action message-sound-preview-button"
                        onClick={() => void previewMessageSound()}
                        aria-label={t("profile.soundPreview")}
                      >
                        <Volume2 size={17} aria-hidden="true" />
                        {t("profile.soundPreview")}
                      </button>
                    </div>
                  )}
                  {!isDesktopBuild && (
                    <div className="settings-row">
                      <div>
                        <strong>{t("profile.testNotification")}</strong>
                        <small>{t("profile.testNotificationHint")}</small>
                      </div>
                      <button
                        type="button"
                        className="settings-action"
                        onClick={() => void sendTestPush()}
                        disabled={pushBusy || !pushEnabled}
                      >
                        {t("common.test")}
                      </button>
                    </div>
                  )}
                  <div className="settings-row">
                    <div>
                      <strong>{t("profile.autoTranslate")}</strong>
                    </div>
                    <button
                      type="button"
                      className={`switch-button ${autoTranslate ? "on" : ""}`}
                      onClick={() => changeAutoTranslate(!autoTranslate)}
                      aria-label={t("profile.autoTranslate")}
                      role="switch"
                      aria-checked={autoTranslate}
                    >
                      <span />
                    </button>
                  </div>
                  <button
                    type="button"
                    className="settings-row settings-row-button translation-locale-row"
                    onClick={() => {
                      setTranslationSettingsSearch("");
                      setTranslationPickerOpen(true);
                    }}
                  >
                    <div>
                      <strong>{t("profile.translationLanguage")}</strong>
                      <small>{t("profile.translationLanguageHint")}</small>
                    </div>
                    <span className="settings-current-locale">
                      <b aria-hidden="true">{selectedLanguage?.flag || "🌐"}</b>
                      <span>
                        {selectedLanguage?.localizedLanguage ||
                          targetLanguage.toUpperCase()}
                      </span>
                      <i aria-hidden="true">›</i>
                    </span>
                  </button>
                  {!isStandalone && (
                    <button
                      type="button"
                      className="settings-row settings-row-button settings-install-row"
                      onClick={() => void installApp()}
                    >
                      <span className="settings-account-label">
                        <Download size={19} aria-hidden="true" />
                        {t("profile.install")}
                      </span>
                      <span
                        className="settings-account-chevron"
                        aria-hidden="true"
                      >
                        ›
                      </span>
                    </button>
                  )}
                  <button
                    type="button"
                    className="settings-row settings-row-button settings-logout-row"
                    onClick={() => logout()}
                  >
                    <span className="settings-account-label">
                      <LogOut size={19} aria-hidden="true" />
                      {t("profile.logout")}
                    </span>
                    <span
                      className="settings-account-chevron"
                      aria-hidden="true"
                    >
                      ›
                    </span>
                  </button>
                </section>
              </>
            )}

            {translationPickerOpen && (
              <div
                className="locale-picker-overlay"
                role="dialog"
                aria-modal="true"
                aria-label={t("profile.translationLanguage")}
              >
                <button
                  type="button"
                  className="locale-picker-backdrop"
                  aria-label={t("common.close")}
                  onClick={() => setTranslationPickerOpen(false)}
                />
                <section className="locale-picker-sheet">
                  <header>
                    <div>
                      <strong>{t("profile.translationLanguage")}</strong>
                      <small>{t("translation.subtitle")}</small>
                    </div>
                    <button
                      type="button"
                      aria-label={t("common.close")}
                      onClick={() => setTranslationPickerOpen(false)}
                    >
                      ×
                    </button>
                  </header>

                  <label className="locale-picker-search">
                    <span aria-hidden="true">⌕</span>
                    <input
                      type="search"
                      value={translationSettingsSearch}
                      onChange={(event) =>
                        setTranslationSettingsSearch(event.target.value)
                      }
                      placeholder={t("translation.searchPlaceholder")}
                      autoComplete="off"
                      autoCapitalize="none"
                      spellCheck={false}
                    />
                    {translationSettingsSearch && (
                      <button
                        type="button"
                        aria-label={t("common.clearSearch")}
                        onClick={() => setTranslationSettingsSearch("")}
                      >
                        ×
                      </button>
                    )}
                  </label>

                  <div className="locale-picker-list">
                    {visibleTranslationSettingsOptions.map((language) => (
                      <button
                        key={language.value}
                        type="button"
                        className={`locale-option ${targetLanguage === language.value ? "active" : ""}`}
                        onClick={() => changeTargetLanguage(language.value)}
                      >
                        <span className="locale-option-flag" aria-hidden="true">
                          {language.flag}
                        </span>
                        <span className="locale-option-copy">
                          <strong>{language.localizedLanguage}</strong>
                          <small>{language.nativeLanguage}</small>
                          <em>
                            {language.localizedRegion} · {language.nativeRegion}
                          </em>
                        </span>
                        <b>{language.code}</b>
                        {targetLanguage === language.value && (
                          <i aria-hidden="true">✓</i>
                        )}
                      </button>
                    ))}
                    {visibleTranslationSettingsOptions.length === 0 && (
                      <div className="locale-picker-empty">
                        {t("translation.noResults")}
                      </div>
                    )}
                  </div>

                  <footer>{t("translation.languageHint")}</footer>
                </section>
              </div>
            )}

            {localePickerOpen && (
              <div
                className="locale-picker-overlay"
                role="dialog"
                aria-modal="true"
                aria-label={t("locale.title")}
              >
                <button
                  type="button"
                  className="locale-picker-backdrop"
                  aria-label={t("common.close")}
                  onClick={() => setLocalePickerOpen(false)}
                />
                <section className="locale-picker-sheet">
                  <header>
                    <div>
                      <strong>{t("locale.title")}</strong>
                      <small>{t("locale.subtitle")}</small>
                    </div>
                    <button
                      type="button"
                      aria-label={t("common.close")}
                      onClick={() => setLocalePickerOpen(false)}
                    >
                      ×
                    </button>
                  </header>

                  <label className="locale-picker-search">
                    <span aria-hidden="true">⌕</span>
                    <input
                      type="search"
                      value={localeSearch}
                      onChange={(event) => setLocaleSearch(event.target.value)}
                      placeholder={t("locale.searchPlaceholder")}
                      autoComplete="off"
                      autoCapitalize="none"
                      spellCheck={false}
                    />
                    {localeSearch && (
                      <button
                        type="button"
                        aria-label={t("common.clearSearch")}
                        onClick={() => setLocaleSearch("")}
                      >
                        ×
                      </button>
                    )}
                  </label>

                  <div className="locale-picker-list">
                    {visibleLocaleOptions.map((language) => (
                      <button
                        key={language.value}
                        type="button"
                        className={`locale-option ${appLocale === language.value ? "active" : ""}`}
                        onClick={() => void changeAppLocale(language.value)}
                      >
                        <span className="locale-option-flag" aria-hidden="true">
                          {language.flag}
                        </span>
                        <span className="locale-option-copy">
                          <strong>{language.localizedLanguage}</strong>
                          {language.nativeLanguage !== language.localizedLanguage && (
                            <small>{language.nativeLanguage}</small>
                          )}
                          <em>
                            {language.localizedRegion}
                            {language.nativeRegion !== language.localizedRegion && ` · ${language.nativeRegion}`}
                          </em>
                        </span>
                        <b>{language.code}</b>
                        {appLocale === language.value && (
                          <i aria-hidden="true">✓</i>
                        )}
                      </button>
                    ))}
                    {visibleLocaleOptions.length === 0 && (
                      <div className="locale-picker-empty">
                        {t("locale.noResults")}
                      </div>
                    )}
                  </div>

                  <footer>{t("locale.dynamicHint")}</footer>
                </section>
              </div>
            )}
            </>}
          </div>
  );
}