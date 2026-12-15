// @vitest-environment jsdom
import { expect, it, vi } from "vitest";
import { createProfileEditorPresentation } from "./createProfileEditorPresentation";

it("guards dirty mobile profile navigation and restores canonical drafts only after confirmation", () => {
  const state: Parameters<typeof createProfileEditorPresentation>[0]["state"] = {
    profileMedia: { username: "me", displayName: "Name", bio: "Bio", city: "City", workplace: "Work", school: "School", avatarSet: false, coverSet: false, updatedAt: "" },
    profileDisplayNameDraft: "Unsaved", profileUsernameDraft: "me", profileBioDraft: "Bio", profileCityDraft: "City",
    profilePublicDetailsDraft: { workplace: "Work", school: "School" }, profileSaving: false, profileBusy: null,
    setProfileDisplayNameDraft: vi.fn(), setProfileUsernameDraft: vi.fn(), setProfileBioDraft: vi.fn(), setProfileCityDraft: vi.fn(),
    setProfilePublicDetailsDraft: vi.fn(), setProfileEditorOpen: vi.fn(),
  };
  const options: Parameters<typeof createProfileEditorPresentation>[0] = {
    state, name: "me", sessionDisplayName: "Name", hasEmail: true, mediaUploading: null,
    saveProfileIdentity: vi.fn(), mobileSettingsScope: "s", mobileSettingsView: "edit",
    setMobileSettingsView: vi.fn(), navigateTab: vi.fn(),
  };
  const confirm = vi.spyOn(window, "confirm").mockReturnValue(false);
  try {
    createProfileEditorPresentation(options).switchTab("feed");
    expect(confirm).toHaveBeenCalledOnce();
    expect(options.navigateTab).not.toHaveBeenCalled();
    expect(state.setProfileDisplayNameDraft).not.toHaveBeenCalled();
    confirm.mockReturnValue(true);
    createProfileEditorPresentation({ ...options, state: { ...state, profileSaving: true } }).switchTab("feed");
    expect(confirm).toHaveBeenCalledOnce();
    expect(options.navigateTab).not.toHaveBeenCalled();
    createProfileEditorPresentation(options).switchTab("feed");
    expect(state.setProfileDisplayNameDraft).toHaveBeenCalledWith("Name");
    expect(state.setProfilePublicDetailsDraft).toHaveBeenCalledWith({ workplace: "Work", school: "School" });
    expect(state.setProfileEditorOpen).toHaveBeenCalledWith(false);
    expect(options.setMobileSettingsView).toHaveBeenCalledWith(null);
    expect(options.navigateTab).toHaveBeenCalledWith("feed");
  } finally { confirm.mockRestore(); }
});
