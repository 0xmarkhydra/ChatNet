// @vitest-environment jsdom
import { act, useState } from "react";
import { createRoot } from "react-dom/client";
import { afterEach, describe, expect, it, vi } from "vitest";
import { SessionContext } from "../../shared/context/SessionContext";
import type { Session } from "../../shared/types/session";
import { MemoryRouter, useLocation, useNavigate } from "react-router-dom";
import { useAppRouteNavigation, visitorReturnPath } from "./useAppRouteNavigation";

vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
const cleanups: Array<() => void> = [];
afterEach(() => { while (cleanups.length) cleanups.pop()!(); });

function mount(path: string, state?: unknown, ownUsername?: string) {
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  let navigation: ReturnType<typeof useAppRouteNavigation>;
  function Probe() {
    navigation = useAppRouteNavigation();
    const location = useLocation();
    const navigate = useNavigate();
    return (
      <>
        <output data-testid="path">{location.pathname + location.search}</output>
        <output data-testid="hash">{location.hash}</output>
        <output data-testid="return">{location.state?.visitorReturnTo ?? ""}</output>
        <output data-testid="tab">{navigation.tab}</output>
        <output data-testid="visitor">{navigation.visitorUsername ?? ""}</output>
        <output data-testid="owner">{String(navigation.ownProfileRoute)}</output>
        <output data-testid="contact">{navigation.contactsScreen}</output>
        <output data-testid="settings">{String(navigation.desktopProfileSettings)}</output>
        <button onClick={() => navigation.setTab("feed")}>Feed</button>
        <button onClick={() => navigation.setTab("profile")}>Profile tab</button>
        <button onClick={() => navigation.setTab(current => current === "feed" ? "chat" : "feed")}>Toggle</button>
        <button onClick={() => navigation.setContactsScreen("invitations")}>Invitations</button>
        <button onClick={() => navigation.setContactsScreen("directory")}>Directory</button>
        <button onClick={() => navigation.setContactsScreen("overview")}>Overview</button>
        <button onClick={() => navigation.setDesktopProfileSettings(true)}>Settings</button>
        <button onClick={() => navigation.setDesktopProfileSettings(false)}>Profile</button>
        <button onClick={() => navigation.openVisitorProfile("alice")}>Open Alice</button>
        <button onClick={() => navigation.openVisitorProfile("alice", "/contacts/requests?invite=alice")}>Open invite visitor</button>
        <button onClick={() => navigation.openVisitorProfile("alice smith")}>Open encoded visitor</button>
        <button onClick={() => navigation.closeVisitor()}>Close visitor</button>
        <button onClick={() => navigate(-1)}>Back</button>
      </>
    );
  }
  const session: Session | null = ownUsername ? { token: "", sessionId: "test", user: { id: 1, username: ownUsername, email: "", displayName: ownUsername } } : null;
  act(() => root.render(
    <MemoryRouter initialEntries={[{ pathname: path, state }]}>
      <SessionContext.Provider value={session ? { session, sessionRef: { current: session } } : null}><Probe /></SessionContext.Provider>
    </MemoryRouter>,
  ));
  cleanups.push(() => { act(() => root.unmount()); host.remove(); });
  const click = (name: string) => {
    const button = Array.from(host.querySelectorAll("button")).find(item => item.textContent === name);
    if (!button) throw new Error("Missing button " + name);
    act(() => button.click());
  };
  const read = (id: string) => host.querySelector(`[data-testid="${id}"]`)?.textContent;
  return { click, read };
}

describe("URL-owned app navigation", () => {
  it("switches tabs through router and supports functional setter", () => {
    const app = mount("/chat");
    app.click("Feed");
    expect(app.read("path")).toBe("/");
    expect(app.read("tab")).toBe("feed");
    app.click("Toggle");
    expect(app.read("path")).toBe("/chat");
    app.click("Back");
    expect(app.read("path")).toBe("/");
  });

  it("returns from Settings to Profile with a single history entry", () => {
    const app = mount("/settings/devices");
    app.click("Profile tab");
    expect(app.read("path")).toBe("/profile");
    expect(app.read("settings")).toBe("false");
    app.click("Back");
    expect(app.read("path")).toBe("/settings/devices");
    expect(app.read("settings")).toBe("true");
  });

  it("maps contacts pages and preserves embedded Calls directory", () => {
    const contacts = mount("/contacts");
    expect(contacts.read("contact")).toBe("directory");
    contacts.click("Invitations");
    expect(contacts.read("path")).toBe("/contacts/requests");
    expect(contacts.read("contact")).toBe("invitations");
    contacts.click("Directory");
    expect(contacts.read("path")).toBe("/contacts");
    expect(contacts.read("contact")).toBe("directory");
    contacts.click("Overview");
    expect(contacts.read("path")).toBe("/contacts/overview");
    expect(contacts.read("contact")).toBe("overview");
    const calls = mount("/contacts/translation");
    calls.click("Directory");
    expect(calls.read("path")).toBe("/contacts");
    calls.click("Invitations");
    expect(calls.read("path")).toBe("/contacts/requests");
  });

  it("keeps Settings URL ownership including direct subroute", () => {
    const app = mount("/profile");
    app.click("Settings");
    expect(app.read("path")).toBe("/settings");
    expect(app.read("settings")).toBe("true");
    app.click("Profile");
    expect(app.read("path")).toBe("/profile");
    const direct = mount("/settings/devices");
    expect(direct.read("settings")).toBe("true");
    direct.click("Settings");
    expect(direct.read("path")).toBe("/settings/devices");
    direct.click("Profile");
    expect(direct.read("path")).toBe("/profile");
  });

  it("opens a visitor profile with URL-encoded username and preserves return context", () => {
    const app = mount("/");
    app.click("Open encoded visitor");
    expect(app.read("path")).toBe("/users/alice%20smith");
    expect(app.read("return")).toBe("/");
    app.click("Close visitor");
    expect(app.read("path")).toBe("/");
    app.click("Back");
    expect(app.read("path")).toBe("/");
  });

  it("preserves the full return location including query and fragment", () => {
    const app = mount("/feed/posts/42?sort=new#comments");
    app.click("Open Alice");
    expect(app.read("path")).toBe("/alice");
    expect(app.read("return")).toBe("/feed/posts/42?sort=new#comments");
    app.click("Open Alice");
    expect(app.read("path")).toBe("/alice");
    app.click("Close visitor");
    expect(app.read("path")).toBe("/feed/posts/42?sort=new");
    expect(app.read("hash")).toBe("#comments");
  });

  it("preserves an explicit invite return location instead of the current legacy URL", () => {
    const app = mount("/contacts?invite=alice");
    app.click("Open invite visitor");
    expect(app.read("path")).toBe("/alice");
    expect(app.read("return")).toBe("/contacts/requests?invite=alice");
    app.click("Close visitor");
    expect(app.read("path")).toBe("/contacts/requests?invite=alice");
  });

  it("returns from visitor profile to safe internal return location", () => {
    const app = mount("/users/alice", { visitorReturnTo: "/feed/posts/42?tab=feed#comments" });
    app.click("Close visitor");
    expect(app.read("path")).toBe("/feed/posts/42?tab=feed");
    const unsafe = mount("/users/alice", { visitorReturnTo: "//outside.example" });
    unsafe.click("Close visitor");
    expect(unsafe.read("path")).toBe("/profile");
  });
});

describe("visitor return target validation", () => {
  it("accepts internal paths and rejects external or malformed values", () => {
    expect(visitorReturnPath("/feed/posts/42?post=42#comments")).toBe("/feed/posts/42?post=42#comments");
    for (const value of [null, undefined, {}, "https://outside.example", "//outside.example", "/\\outside.example", "/feed\n", "/feed\u0000"]) {
      expect(visitorReturnPath(value)).toBe("/profile");
    }
  });
});

it("selects own versus visitor views and returns from settings to the canonical own profile", () => {
  const app = mount("/ALICE", undefined, "alice");
  expect(app.read("tab")).toBe("profile");
  expect(app.read("visitor")).toBe("");
  expect(app.read("owner")).toBe("true");
  app.click("Settings");
  expect(app.read("owner")).toBe("false");
  app.click("Profile");
  expect(app.read("path")).toBe("/alice");
  const visitor = mount("/alice", undefined, "bob");
  expect(visitor.read("visitor")).toBe("alice");
  expect(visitor.read("owner")).toBe("false");
  visitor.click("Profile tab");
  expect(visitor.read("path")).toBe("/bob");
  expect(visitor.read("visitor")).toBe("");
  expect(visitor.read("owner")).toBe("true");
  const reserved = mount("/users/chat", undefined, "chat");
  expect(reserved.read("visitor")).toBe("");
  expect(reserved.read("owner")).toBe("true");
  reserved.click("Settings");
  reserved.click("Profile");
  expect(reserved.read("path")).toBe("/users/chat");
});
it("does not activate owner-only timeline on unsupported profile paths", () => {
  for (const path of ["/profile/invalid", "/users", "/users/%2F", "/settings/privacy", "/alice/unknown"]) {
    expect(mount(path, undefined, "alice").read("owner")).toBe("false");
  }
  for (const path of ["/profile", "/PROFILE/", "/alice", "/users/ALICE"]) {
    expect(mount(path, undefined, "alice").read("owner")).toBe("true");
  }
});
it("replaces the current own-profile URL after a confirmed rename, but does not hijack other pages", () => {
  const root = createRoot(document.createElement("div"));
  const first: Session = { token: "before", sessionId: "A", user: { id: 1, username: "alice", displayName: "Alice", email: "" } };
  let nav!: ReturnType<typeof useAppRouteNavigation>;
  let currentPath = "";
  let currentHash = "";
  let currentState: unknown;
  function Probe({ save }: { save: (next: Session) => void }) {
    nav = useAppRouteNavigation(save);
    const location = useLocation();
    currentPath = location.pathname + location.search;
    currentHash = location.hash;
    currentState = location.state;
    return null;
  }
  function SessionHarness() {
    const [session, setSession] = useState(first);
    return <SessionContext.Provider value={{ session, sessionRef: { current: session } }}>
      <Probe save={setSession} />
    </SessionContext.Provider>;
  }
  try {
    act(() => root.render(<MemoryRouter initialEntries={[{ pathname: "/alice", search: "?from=profile", hash: "#photos", state: { visitorReturnTo: "/chat" } }]}><SessionHarness /></MemoryRouter>));
    const renamed = { ...first, token: "after", user: { ...first.user, username: "alice.new" } };
    act(() => nav.saveProfileSession(renamed));
    expect(currentPath).toBe("/alice.new?from=profile");
    expect(currentHash).toBe("#photos");
    expect(currentState).toEqual({ visitorReturnTo: "/chat" });
    expect(nav.visitorUsername).toBeNull();
    act(() => nav.openVisitorProfile("bob"));
    act(() => nav.saveProfileSession({ ...renamed, user: { ...renamed.user, username: "alice.next" } }));
    expect(currentPath).toBe("/bob");
    expect(nav.visitorUsername).toBe("bob");
    act(() => nav.setTab("profile"));
    expect(currentPath).toBe("/alice.next");
  } finally { act(() => root.unmount()); }
});