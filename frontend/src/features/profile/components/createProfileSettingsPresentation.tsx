import type { ComponentProps } from "react";
import ProfileIdentityForm from "./ProfileIdentityForm";
import PrivacyControls from "./PrivacyControls";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

type Identity = ComponentProps<typeof ProfileIdentityForm>;
type Privacy = ComponentProps<typeof PrivacyControls>;
const identityFields = ["profileDisplayNameDraft", "setProfileDisplayNameDraft", "profileUsernameDraft", "setProfileUsernameDraft", "profileSaving", "profileMedia"] as const;
type IdentityState = Pick<Identity, typeof identityFields[number]> & {
  profileCityDraft: Identity["cityDraft"];
  setProfileCityDraft: Identity["setCityDraft"];
  profilePublicDetailsDraft: Identity["publicDetailsDraft"];
  setProfilePublicDetailsDraft: Identity["setPublicDetailsDraft"];
};

/** Bind the existing form components without changing their identity or mount lifetime. */
export function createProfileSettingsPresentation({ state, privacy, saveProfileIdentity, t }: {
  state: IdentityState; privacy: Privacy;
  saveProfileIdentity: Identity["saveProfileIdentity"]; t: Identity["t"];
}) {
  return {
    profileIdentityForm: <ProfileIdentityForm {...pickViewProps(state, identityFields)}
      saveProfileIdentity={saveProfileIdentity} t={t}
      cityDraft={state.profileCityDraft} setCityDraft={state.setProfileCityDraft}
      publicDetailsDraft={state.profilePublicDetailsDraft} setPublicDetailsDraft={state.setProfilePublicDetailsDraft} />,
    profilePrivacyControls: <PrivacyControls {...pickViewProps(privacy, ["privacyLoading", "privacyError", "setPrivacyRetry", "privacy", "privacyBusy", "changePrivacy"])} />,
  };
}
