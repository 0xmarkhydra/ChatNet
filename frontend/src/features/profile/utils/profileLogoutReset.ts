import type { useProfileState } from "../hooks/useProfileState";

type Profile = ReturnType<typeof useProfileState>;

export function resetProfileVisitOnLogout(profile: Pick<Profile, "profileLoadSequence" | "profilePagingBusy" | "setProfileTimelineOpen" | "setProfileComposerOpen">) {
  ++profile.profileLoadSequence.current;
  profile.profilePagingBusy.current = false;
  profile.setProfileTimelineOpen(false);
  profile.setProfileComposerOpen(false);
}

export function resetProfilePostsOnLogout(profile: Pick<Profile, "setProfilePosts" | "setProfileHasMore" | "setProfilePostsBusy" | "setProfilePostsError">) {
  profile.setProfilePosts([]);
  profile.setProfileHasMore(false);
  profile.setProfilePostsBusy(false);
  profile.setProfilePostsError("");
}
