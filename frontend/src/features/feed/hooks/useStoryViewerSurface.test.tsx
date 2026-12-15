// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useStoryViewerSurface } from "./useStoryViewerSurface";
import type { Story } from "../types";
import { useStoryReferenceViewer } from "./useStoryReferenceViewer";

vi.mock("./useStoryReferenceViewer", () => ({ useStoryReferenceViewer: vi.fn() }));

it("never falls back to cached feed stories on reference denial and retries the correct source", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const story: Story = { id: 7, author: "peer", text: "feed cache", background: "teal", createdAt: "2026-12-09T00:00:00Z", expiresAt: "2026-12-10T00:00:00Z" };
  const verified = { ...story, text: "authorized" };
  const retry = vi.fn();
  const refreshStories = vi.fn(async () => {});
  const request = vi.fn();
  const setActiveStoryId = vi.fn();
  const ownOlder: Story = { ...story, id: 8, author: "me", createdAt: "2026-12-07T00:00:00Z" };
  const ownNewer: Story = { ...ownOlder, id: 9, createdAt: "2026-12-08T00:00:00Z" };
  const mocked = vi.mocked(useStoryReferenceViewer);
  let result!: ReturnType<typeof useStoryViewerSurface>;
  function Probe({ isStoryReply }: { isStoryReply: boolean }) {
    result = useStoryViewerSurface({ sessionId: "s", isStoryReply, activeStoryId: 7, request, stories: [story, ownNewer, ownOlder], storyLoadState: "ready", refreshStories, name: "me", setActiveStoryId });
    return null;
  }
  const render = (isStoryReply: boolean) => act(() => root.render(<Probe isStoryReply={isStoryReply} />));
  try {
    mocked.mockReturnValue({ story: null, status: "error", retry });
    render(false);
    expect(mocked).toHaveBeenLastCalledWith("s", null, request);
    expect(result.activeStory).toBe(story);
    expect(result.viewerStories).toEqual([story, ownNewer, ownOlder]);
    result.openOwnStory?.();
    expect(setActiveStoryId).toHaveBeenCalledWith(8);
    result.retryViewer();
    expect(refreshStories).toHaveBeenCalledOnce();
    render(true);
    expect(mocked).toHaveBeenLastCalledWith("s", 7, request);
    expect(result.activeStory).toBeNull();
    expect(result.viewerStories).toEqual([]);
    expect(result.viewerLoadState).toBe("error");
    result.retryViewer();
    expect(retry).toHaveBeenCalledOnce();
    expect(refreshStories).toHaveBeenCalledOnce();
    mocked.mockReturnValue({ story: verified, status: "ready", retry });
    render(true);
    expect(result.activeStory).toBe(verified);
    expect(result.viewerStories).toEqual([verified]);
    result.openOwnStory?.();
    expect(setActiveStoryId).toHaveBeenLastCalledWith(8);
  } finally { act(() => root.unmount()); vi.clearAllMocks(); vi.unstubAllGlobals(); }
});