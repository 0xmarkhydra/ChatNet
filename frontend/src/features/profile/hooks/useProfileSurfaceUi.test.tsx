// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { MemoryRouter, useLocation } from "react-router-dom";
import { expect, it, vi } from "vitest";
import { useProfileSurfaceUi } from "./useProfileSurfaceUi";

it("keeps mobile settings in the profile URL and restores focus on timeline close", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const button = document.createElement("button");
  const focus = vi.spyOn(button, "focus");
  const setProfileTimelineOpen = vi.fn();
  const setProfileComposerOpen = vi.fn();
  const setProfileEditorOpen = vi.fn();
  const frame = vi.fn((callback: FrameRequestCallback) => { callback(0); return 1; });
  vi.stubGlobal("requestAnimationFrame", frame);
  const base: Parameters<typeof useProfileSurfaceUi>[0] = {
    state: { isProfileDesktop: false, profileTimelineOpen: true, setProfileTimelineOpen, profileIdentityRef: { current: button }, setProfileComposerOpen, setProfileEditorOpen },
    ownProfileRoute: true, sessionId: "A",
  };
  let result!: ReturnType<typeof useProfileSurfaceUi>;
  let path = "";
  function Probe({ props }: { props: typeof base }) { result = useProfileSurfaceUi(props); path = useLocation().pathname; return null; }
  const render = (patch: Partial<typeof base> = {}) => act(() => root.render(<MemoryRouter initialEntries={["/mia"]}><Probe props={{ ...base, ...patch }} /></MemoryRouter>));
  try {
    render();
    act(() => result.setMobileSettingsView("menu"));
    expect(result.mobileSettingsScope).toBe("A");
    expect(path).toBe("/mia/settings");
    expect(result.mobileSettingsView).toBe("menu");
    act(() => result.setMobileSettingsView("privacy"));
    expect(path).toBe("/mia/settings/privacy");
    expect(result.mobileSettingsView).toBe("privacy");
    act(() => result.setMobileSettingsView("edit"));
    expect(path).toBe("/mia/settings/edit");
    expect(result.mobileSettingsView).toBe("edit");
    act(() => result.setMobileSettingsView(null));
    expect(path).toBe("/mia");
    expect(result.mobileSettingsView).toBeNull();
    act(() => result.setMobileSettingsView("blocked"));
    expect(path).toBe("/mia/settings/blocked");
    expect(setProfileComposerOpen).not.toHaveBeenCalled();
    expect(setProfileEditorOpen).not.toHaveBeenCalled();
    render({ ownProfileRoute: false });
    expect(result.mobileSettingsView).toBeNull();
    expect(setProfileComposerOpen).toHaveBeenCalledExactlyOnceWith(false);
    expect(setProfileEditorOpen).toHaveBeenCalledExactlyOnceWith(false);
    expect(result.profileTimelineVisible).toBe(false);
    expect(result.mobileSettingsView).toBeNull();
    render();
    expect(result.mobileSettingsView).toBe("blocked");
    render({ state: { ...base.state, isProfileDesktop: true } });
    expect(result.desktopProfileOverview).toBe(true);
    expect(result.profileTimelineVisible).toBe(true);
    expect(result.mobileSettingsScope).toBeNull();
    render({ state: { ...base.state, isProfileDesktop: true }, ownProfileRoute: false });
    expect(result.desktopProfileOverview).toBe(false);
    expect(result.profileTimelineVisible).toBe(false);
    expect(result.mobileSettingsScope).toBeNull();
    result.closeProfileTimeline();
    expect(setProfileTimelineOpen).toHaveBeenCalledWith(false);
    expect(frame).toHaveBeenCalledOnce();
    expect(focus).toHaveBeenCalledOnce();
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); }
});