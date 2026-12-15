import type { FormEvent } from "react";
import type { Tab } from "../../../shared/types/navigation";
import { profileEditDraft } from "../utils/profileEditDraft";
import { confirmMobileProfileExit, mobileProfileDirty } from "../components/MobileProfileEditor";
import { isMobileProfileEdit, type MobileProfileSettingsView } from "../components/MobileProfileSettings";
import type { useProfileState } from "./useProfileState";

type ProfileEditState = Pick<ReturnType<typeof useProfileState>,
  "profileMedia" | "profileDisplayNameDraft" | "profileUsernameDraft" | "profileBioDraft" | "profileCityDraft" | "profilePublicDetailsDraft" |
  "profileSaving" | "profileBusy" | "setProfileDisplayNameDraft" | "setProfileUsernameDraft" | "setProfileBioDraft" | "setProfileCityDraft" | "setProfilePublicDetailsDraft" | "setProfileEditorOpen">;

/** Shared desktop/mobile draft discard, identity fields and guarded navigation. */
export function createProfileEditorPresentation({ state, name, sessionDisplayName, hasEmail, mediaUploading, saveProfileIdentity, mobileSettingsScope, mobileSettingsView, setMobileSettingsView, navigateTab }: {
  state: ProfileEditState; name: string; sessionDisplayName: string; hasEmail: boolean;
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  saveProfileIdentity: (event: FormEvent) => void;
  mobileSettingsScope: string | null; mobileSettingsView: MobileProfileSettingsView;
  setMobileSettingsView: (view: MobileProfileSettingsView) => void;
  navigateTab: (tab: Tab) => void;
}) {
  const { profileMedia, profileDisplayNameDraft, profileUsernameDraft, profileBioDraft, profileCityDraft, profilePublicDetailsDraft, profileSaving, profileBusy, setProfileDisplayNameDraft, setProfileUsernameDraft, setProfileBioDraft, setProfileCityDraft, setProfilePublicDetailsDraft, setProfileEditorOpen } = state;
  const discardDesktopProfileEdits = () => {
    const draft = profileEditDraft(profileMedia, name, sessionDisplayName);
    setProfileDisplayNameDraft(draft.displayName);
    setProfileUsernameDraft(draft.username);
    setProfileBioDraft(draft.bio);
    setProfileCityDraft(draft.city);
    setProfilePublicDetailsDraft(draft.publicDetails);
    setProfileEditorOpen(false);
  };

  const mobileEditor = {
    profile: profileMedia,
    username: name,
    displayName: profileMedia?.displayName || sessionDisplayName || name,
    hasEmail,
    displayNameDraft: profileDisplayNameDraft,
    setDisplayNameDraft: setProfileDisplayNameDraft,
    usernameDraft: profileUsernameDraft,
    setUsernameDraft: setProfileUsernameDraft,
    bioDraft: profileBioDraft,
    setBioDraft: setProfileBioDraft,
    cityDraft: profileCityDraft,
    setCityDraft: setProfileCityDraft,
    publicDetailsDraft: profilePublicDetailsDraft,
    setPublicDetailsDraft: setProfilePublicDetailsDraft,
    saving: profileSaving,
    mediaBusy: profileBusy !== null || mediaUploading === "profile",
    onSave: saveProfileIdentity,
    onDiscard: discardDesktopProfileEdits,
  };
  const switchTab = (nextTab: Tab) => {
    if (mobileSettingsScope && mobileSettingsView) {
      if (isMobileProfileEdit(mobileSettingsView)) {
        if (profileSaving || !confirmMobileProfileExit(mobileProfileDirty(mobileEditor))) return;
        discardDesktopProfileEdits();
      }
      setMobileSettingsView(null);
    }
    navigateTab(nextTab);
  };

  return { discardDesktopProfileEdits, mobileEditor, switchTab };
}
