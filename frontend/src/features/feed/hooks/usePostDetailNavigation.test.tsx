// @vitest-environment jsdom
import { act, useState } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { HashRouter, MemoryRouter, useLocation, useNavigate } from "react-router-dom";
import { usePostDetailNavigation } from "./usePostDetailNavigation";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
const cleanup: Array<() => void> = [];

function mount(router: "memory" | "hash", url = "/?sort=latest") {
  const container = document.createElement("div");
  document.body.append(container);
  const root = createRoot(container);

  function Probe() {
    const location = useLocation();
    const navigate = useNavigate();
    const [active, setActive] = useState<number | null>(null);
    const { focusedCommentRootId, openFeedCommentThread, openFeedPostDetails, closeFeedPostDetails, replaceFeedPostDetails } = usePostDetailNavigation({ sessionId: 'test-session', setActivePostId: setActive });
    return (
      <div>
        <output data-testid="url">{location.pathname + location.search}</output>
        <output data-testid="active">{active ?? "none"}</output>
        <button onClick={() => openFeedPostDetails(42, "alice")}>Open</button>
        <button onClick={() => openFeedCommentThread(42, 7)}>Open thread</button>
        <button onClick={() => openFeedCommentThread(42)}>Open all comments</button>
        <output data-testid="thread">{focusedCommentRootId(42) ?? "none"}</output>
        <button onClick={() => openFeedPostDetails(0)}>Invalid</button>
        <button onClick={closeFeedPostDetails}>Close</button>
        <button onClick={() => {
          const returnTo = replaceFeedPostDetails();
          navigate("/users/alice", { state: { returnTo } });
        }}>Open profile</button>
        <button onClick={() => navigate(-1)}>Back</button>
        <button onClick={() => navigate(1)}>Forward</button>
        <output data-testid="returnTo">{location.state?.returnTo}</output>
      </div>
    );
  }

  if (router === "hash") window.history.replaceState(null, "", `/#${url}`);
  act(() => {
    root.render(router === "memory"
      ? <MemoryRouter initialEntries={[url]}><Probe /></MemoryRouter>
      : <HashRouter><Probe /></HashRouter>);
  });
  cleanup.push(() => {
    act(() => root.unmount());
    container.remove();
    window.history.replaceState(null, "", "/");
  });
  const click = (label: string) => {
    const button = Array.from(container.querySelectorAll("button")).find((item) => item.textContent === label);
    if (!button) throw new Error(`Missing button ${label}`);
    act(() => button.click());
  };
  const text = (id: string) => container.querySelector(`[data-testid="${id}"]`)?.textContent;
  return { click, text };
}

afterEach(() => {
  while (cleanup.length) cleanup.pop()!();
});

describe("post details use a permalink", () => {
  it("keeps a selected thread associated with its post and clears it for the full discussion", () => {
    const app = mount("memory");
    app.click("Open thread");
    expect(app.text("thread")).toBe("7");
    app.click("Open all comments");
    expect(app.text("thread")).toBe("none");
  });

  it("navigates to a permalink and closes to the feed", () => {
    const app = mount("memory");
    app.click("Open");
    expect(app.text("url")).toBe("/alice/post/42?sort=latest");
    expect(app.text("active")).toBe("none");
    app.click("Close");
    expect(app.text("url")).toBe("/?sort=latest");
    expect(app.text("active")).toBe("none");
    app.click("Invalid");
    expect(app.text("active")).toBe("none");
  });

  it("returns to the exact source entry and preserves forward history", () => {
    const app = mount("memory", "/users/bob?tab=posts");
    app.click("Open");
    app.click("Close");
    expect(app.text("url")).toBe("/users/bob?tab=posts");
    app.click("Forward");
    expect(app.text("url")).toBe("/alice/post/42");
  });

  it("removes the post identifier when closing a shared link", () => {
    const app = mount("memory", "/alice/post/42?sort=latest");
    app.click("Open");
    app.click("Close");
    expect(app.text("url")).toBe("/?sort=latest");
    expect(app.text("active")).toBe("none");
  });

  it("replaces a shared post entry before opening a profile, so Back cannot reopen it", () => {
    const app = mount("memory", "/feed/posts/42?ref=share&sort=latest#today");
    app.click("Open");
    app.click("Open profile");
    expect(app.text("url")).toBe("/users/alice");
    expect(app.text("active")).toBe("none");
    expect(app.text("returnTo")).toBe("/?sort=latest#today");
    app.click("Back");
    expect(app.text("url")).toBe("/?sort=latest");
    expect(app.text("active")).toBe("none");
  });

  it("keeps Desktop hash routes intact and supports closing legacy links", () => {
    const app = mount("hash", "/feed?sort=latest&post=42");
    app.click("Open");
    expect(window.location.hash).toBe("#/alice/post/42?sort=latest");
    expect(window.location.search).toBe("");
    app.click("Close");
    expect(window.location.hash).toBe("#/?sort=latest");
  });
});