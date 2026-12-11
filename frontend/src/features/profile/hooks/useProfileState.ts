import { useState, useEffect, useRef, type Dispatch, type SetStateAction } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { type Post } from "../../feed";
import type { ProfilePublicDetails, ProfileMediaState } from "../types";

export type UseProfileStateDeps = {
  sessionId: string | null;
  ownProfileRoute?: boolean;
};

export function useProfileState({ sessionId, ownProfileRoute = false }: UseProfileStateDeps) {
  const [profileTimelineOpen, setProfileTimelineOpen] = useState(ownProfileRoute);
  const [previousOwnProfileRoute, setPreviousOwnProfileRoute] = useState(ownProfileRoute);
  // A fresh URL visit opens the timeline on mobile; local account-menu toggles remain intact.
  if (previousOwnProfileRoute !== ownProfileRoute) {
    setPreviousOwnProfileRoute(ownProfileRoute);
    setProfileTimelineOpen(ownProfileRoute);
  }
  const [isProfileDesktop, setIsProfileDesktop] = useState(
    () => window.matchMedia("(min-width: 761px)").matches,
  );
  useEffect(() => {
    const query = window.matchMedia("(min-width: 761px)");
    const onResize = (event: MediaQueryListEvent) =>
      setIsProfileDesktop(event.matches);
    query.addEventListener("change", onResize);
    return () => query.removeEventListener("change", onResize);
  }, []);
  const [profileComposerOpen, setProfileComposerOpen] = useState(false);
  const [profileEditorOpen, setProfileEditorOpen] = useState(false);
  // Profile timeline belongs to a login visit, even when switching A → B → A.
  const [profilePosts, setProfilePosts] = useScopedState<Post[]>(sessionId, []);
  const [profilePostsBusy, setProfilePostsBusy] = useScopedState(sessionId, false);
  const [profilePostsError, setProfilePostsError] = useScopedState(sessionId, "");
  const [profileHasMore, setProfileHasMore] = useScopedState(sessionId, false);
  const profileLoadSequence = useRef(0);
  const profilePagingBusy = useRef(false);
  const profileIdentityRef = useRef<HTMLButtonElement>(null);
  const profileHeadingRef = useRef<HTMLHeadingElement>(null);
  const avatarFileInputRef = useRef<HTMLInputElement>(null);
  const coverFileInputRef = useRef<HTMLInputElement>(null);
  const [profileMedia, setProfileMedia] = useScopedState<ProfileMediaState | null>(sessionId, null);
  const [profileBusy, setProfileBusy] = useScopedState<"avatar" | "cover" | null>(sessionId, null);
  const [profileDisplayNameDraft, setProfileDisplayNameDraft] = useScopedState(sessionId, "");
  const [profileUsernameDraft, setProfileUsernameDraft] = useScopedState(sessionId, "");
  const [profileBioDraft, setProfileBioDraft] = useScopedState(sessionId, "");
  const [profileCityDraft, setProfileCityDraft] = useScopedState(sessionId, "");
  const [profilePublicDetailsDraft, setProfilePublicDetailsDraft] = useScopedState<ProfilePublicDetails>(sessionId, { workplace: "", school: "" });
  const [profileSaving, setProfileSaving] = useScopedState(sessionId, false);

  return {
    isProfileDesktop,
    profileBioDraft,
    profileBusy,
    profileCityDraft,
    profilePublicDetailsDraft,
    profileComposerOpen,
    profileDisplayNameDraft,
    profileEditorOpen,
    profileHasMore,
    profileHeadingRef,
    avatarFileInputRef,
    coverFileInputRef,
    profileIdentityRef,
    profileLoadSequence,
    profileMedia,
    profilePagingBusy,
    profilePosts,
    profilePostsBusy,
    profilePostsError,
    profileSaving,
    profileTimelineOpen,
    profileUsernameDraft,
    setProfileBioDraft,
    setProfileBusy,
    setProfileCityDraft,
    setProfilePublicDetailsDraft,
    setProfileComposerOpen,
    setProfileDisplayNameDraft,
    setProfileEditorOpen,
    setProfileHasMore,
    setProfileMedia,
    setProfilePosts,
    setProfilePostsBusy,
    setProfilePostsError,
    setProfileSaving,
    setProfileTimelineOpen,
    setProfileUsernameDraft,
  };
}

export function useProfileSurfaceLifecycle(
  visible: boolean,
  setComposerOpen: Dispatch<SetStateAction<boolean>>,
  setEditorOpen: Dispatch<SetStateAction<boolean>>,
) {
  useEffect(() => {
    if (!visible) {
      setComposerOpen(false);
      setEditorOpen(false);
    }
  }, [visible, setComposerOpen, setEditorOpen]);
}