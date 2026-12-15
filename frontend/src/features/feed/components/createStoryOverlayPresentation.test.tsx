// @vitest-environment jsdom
import { act, useState } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { StoryOverlayProps } from "./StoryOverlay";
import type { StoryDraftOverlayProps } from "./StoryDraftOverlay";
import { createStoryOverlayPresentation } from "./createStoryOverlayPresentation";
import type { Story } from "../types";

vi.mock("./StoryOverlay", () => ({
  default: function StoryOverlayMock({ activeStory }: StoryOverlayProps) {
    const [draft, setDraft] = useState("");
    return activeStory ? <input data-testid="reply" value={draft} onChange={e => setDraft(e.currentTarget.value)} onClick={() => setDraft("reply draft")} /> : null;
  },
}));
vi.mock("./StoryDraftOverlay", () => ({
  default: ({ draftKey }: StoryDraftOverlayProps) => <div data-testid="draft" data-owner={draftKey} />,
}));
vi.mock("./StoryRouteStatus", () => ({
  default: ({ onClose, onRetry }: { onClose: () => void; onRetry: () => void }) =>
    <><button data-testid="close" onClick={onClose} /><button data-testid="retry" onClick={onRetry} /></>,
}));

it("retains viewer reply state within a session, resets it across sessions and gates draft overlays by tab", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const host = document.createElement("div");
  const root = createRoot(host);
  const story: Story = { id: 7, author: "user", createdAt: "", expiresAt: "", text: "Story", background: "berry" };
  const retryViewer = vi.fn();
  const setActiveStoryId = vi.fn();
  const base: Parameters<typeof createStoryOverlayPresentation>[0] = {
    sessionId: "A", userId: 42, tab: "feed", mediaUploading: null,
    request: vi.fn(), name: "user", openVisitor: vi.fn(), openMessages: vi.fn(),
    ui: { activeStoryId: 7, setActiveStoryId, storyBusy: false },
    viewer: { activeStory: story, viewerStories: [story], viewerLoadState: "ready", retryViewer, openOwnStory: vi.fn() },
    actions: { createStory: vi.fn(), deleteStory: vi.fn(), replyToStory: vi.fn(), reportStory: vi.fn(), shareStory: vi.fn() },
    creation: { storyDraft: { kind: "choose" }, setStoryDraft: vi.fn() },
  };
  const render = async (options = base) => {
    const overlays = createStoryOverlayPresentation(options);
    await act(async () => root.render(<>{overlays.viewer}{overlays.draft}</>));
  };
  const reply = () => host.querySelector<HTMLInputElement>('[data-testid="reply"]');
  const draft = () => host.querySelector('[data-testid="draft"]');
  try {
    await render();
    expect(draft()?.getAttribute("data-owner")).toBe("42");
    await act(async () => reply()?.click());
    expect(reply()?.value).toBe("reply draft");
    await render({ ...base, viewer: { ...base.viewer, activeStory: null, viewerLoadState: "error" } });
    expect(reply()).toBeNull();
    await act(async () => host.querySelector<HTMLButtonElement>('[data-testid="retry"]')?.click());
    expect(retryViewer).toHaveBeenCalledOnce();
    await act(async () => host.querySelector<HTMLButtonElement>('[data-testid="close"]')?.click());
    expect(setActiveStoryId).toHaveBeenCalledWith(null);
    await render();
    expect(reply()?.value).toBe("reply draft");
    await render({ ...base, tab: "chat" });
    expect(draft()).toBeNull();
    expect(reply()?.value).toBe("reply draft");
    await render({ ...base, tab: "profile", sessionId: "B", userId: 43 });
    expect(draft()?.getAttribute("data-owner")).toBe("43");
    expect(reply()?.value).toBe("");
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});