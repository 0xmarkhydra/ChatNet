import type { ComponentProps } from "react";
import type ProfileSection from "./ProfileSection";
import type ProfileOverviewSection from "./ProfileOverviewSection";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

/** Explicit desktop and mobile profile view contracts. */
const ProfileSectionFields = {
  state: [
    "isProfileDesktop", "profileBusy", "profileHasMore", "profileHeadingRef", "avatarFileInputRef",
    "coverFileInputRef", "profileIdentityRef", "profileMedia", "profilePosts", "profilePostsBusy",
    "profilePostsError", "profileTimelineOpen", "setProfileComposerOpen", "setProfileEditorOpen",
    "setProfileTimelineOpen",
  ],
  privacy: [
    "privacy", "privacyBusy", "privacyError", "privacyLoading", "savePrivacy", "setPrivacyRetry",
  ],
  locale: [
    "appLocale", "localePickerOpen", "localeSearch", "setLocalePickerOpen", "setLocaleSearch",
    "setTranslationPickerOpen", "translationPickerOpen", "uiLocaleLoading",
  ],
  blocked: [
    "blockedBusy", "blockedError", "blockedOpen", "blockedUsers", "setBlockedOpen",
  ],
  sessions: [
    "managedSessions", "sessionsBusy", "sessionsError", "sessionsOpen", "setSessionsOpen",
  ],
  push: [
    "installApp", "previewMessageSound", "sendTestPush", "toggleMessageSound", "togglePush", "pushEnabled",
    "pushBusy",
  ],
  translation: [
    "autoTranslate", "targetLanguage",
  ],
} as const satisfies Record<string, readonly (keyof ComponentProps<typeof ProfileSection>)[]>;

type ProfileSectionProps = ComponentProps<typeof ProfileSection>;
type ProfileSectionOwners = { [Group in keyof typeof ProfileSectionFields]: Pick<ProfileSectionProps, (typeof ProfileSectionFields)[Group][number]> };

export function createProfileSectionBindings(owners: ProfileSectionOwners): Pick<ProfileSectionProps, (typeof ProfileSectionFields)[keyof typeof ProfileSectionFields][number]> {
  return {
    ...pickViewProps(owners.state, ProfileSectionFields.state),
    ...pickViewProps(owners.privacy, ProfileSectionFields.privacy),
    ...pickViewProps(owners.locale, ProfileSectionFields.locale),
    ...pickViewProps(owners.blocked, ProfileSectionFields.blocked),
    ...pickViewProps(owners.sessions, ProfileSectionFields.sessions),
    ...pickViewProps(owners.push, ProfileSectionFields.push),
    ...pickViewProps(owners.translation, ProfileSectionFields.translation),
  };
}

const ProfileOverviewSectionFields = {
  state: [
    "profileBioDraft", "profileBusy", "profileCityDraft", "profileDisplayNameDraft", "profileEditorOpen",
    "profileHasMore", "avatarFileInputRef", "coverFileInputRef", "profileMedia", "profilePosts",
    "profilePostsBusy", "profilePostsError", "profileSaving", "profileUsernameDraft", "setProfileBioDraft",
    "setProfileCityDraft", "setProfileComposerOpen", "setProfileDisplayNameDraft", "setProfileEditorOpen",
    "setProfileUsernameDraft",
  ],
  privacy: [
    "privacy", "privacyBusy", "privacyError", "privacyLoading", "changePrivacy", "setPrivacyRetry",
  ],
} as const satisfies Record<string, readonly (keyof ComponentProps<typeof ProfileOverviewSection>)[]>;

type ProfileOverviewSectionProps = ComponentProps<typeof ProfileOverviewSection>;
type ProfileOverviewSectionOwners = { [Group in keyof typeof ProfileOverviewSectionFields]: Pick<ProfileOverviewSectionProps, (typeof ProfileOverviewSectionFields)[Group][number]> };

export function createProfileOverviewSectionBindings(owners: ProfileOverviewSectionOwners): Pick<ProfileOverviewSectionProps, (typeof ProfileOverviewSectionFields)[keyof typeof ProfileOverviewSectionFields][number]> {
  return {
    ...pickViewProps(owners.state, ProfileOverviewSectionFields.state),
    ...pickViewProps(owners.privacy, ProfileOverviewSectionFields.privacy),
  };
}
