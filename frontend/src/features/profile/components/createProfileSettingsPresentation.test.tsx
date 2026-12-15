import { expect, it, vi } from "vitest";
import ProfileIdentityForm from "./ProfileIdentityForm";
import PrivacyControls from "./PrivacyControls";
import { createProfileSettingsPresentation } from "./createProfileSettingsPresentation";

it("keeps existing form identities and binds draft and privacy callbacks without leaking controller fields", () => {
  const options: Parameters<typeof createProfileSettingsPresentation>[0] = {
    state: {
      profileDisplayNameDraft: "Draft", setProfileDisplayNameDraft: vi.fn(),
      profileUsernameDraft: "me", setProfileUsernameDraft: vi.fn(),
      profileSaving: true, profileMedia: null, profileCityDraft: "Hanoi", setProfileCityDraft: vi.fn(),
      profilePublicDetailsDraft: { workplace: "Work", school: "School" }, setProfilePublicDetailsDraft: vi.fn(),
    },
    privacy: { privacyLoading: false, privacyError: "retry", privacy: null, privacyBusy: true, setPrivacyRetry: vi.fn(), changePrivacy: vi.fn() },
    saveProfileIdentity: vi.fn(), t: key => key,
  };
  const value = createProfileSettingsPresentation(options);
  expect(value.profileIdentityForm.type).toBe(ProfileIdentityForm);
  expect(value.profileIdentityForm.props).toMatchObject({
    profileSaving: true, cityDraft: "Hanoi", publicDetailsDraft: options.state.profilePublicDetailsDraft,
    setCityDraft: options.state.setProfileCityDraft, saveProfileIdentity: options.saveProfileIdentity,
  });
  expect(value.profileIdentityForm.props).not.toHaveProperty("profileCityDraft");
  expect(value.profilePrivacyControls.type).toBe(PrivacyControls);
  expect(value.profilePrivacyControls.props).toEqual(options.privacy);
});
