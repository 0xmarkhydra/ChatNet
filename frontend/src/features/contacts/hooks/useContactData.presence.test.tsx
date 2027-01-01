// @vitest-environment jsdom
import { act, useLayoutEffect } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { EntityStore } from "../../../shared/api/entityStore";
import { EntityStoreContext } from "../../../shared/context/EntityStoreContext";
import type { AppDataContext } from "../../../shared/types/api";
import type { Session } from "../../../shared/types/session";
import { useContactData } from "./useContactData";

const fixture = {
  schema: "chatnet.entities.v1",
  object: {
    user: { 4: { id: 4, version: 1, username: "fixture", displayName: "Fixture" } },
    contact: { 4: { id: 4, version: 2, nickname: "", note: "", favorite: false } },
  },
  has: { "contact:all": [4] },
  meta: { revisions: { "contact:all": 1 }, hasMore: false },
};

function presence(online: boolean) {
  return Response.json({
    has: { "friendConnections:friends": [4] },
    object: { friendConnections: { 4: { id: 4, username: "fixture", online } } },
  });
}

async function mountContacts() {
  const flag = globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean };
  const previous = flag.IS_REACT_ACT_ENVIRONMENT;
  flag.IS_REACT_ACT_ENVIRONMENT = true;
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  let store = new EntityStore();
  let session = { sessionId: "presence-fixture" } as Session;
  const sessionRef = { current: session };
  const calls: Array<{ resolve: (response: Response) => void; signal?: AbortSignal }> = [];
  const apiFetch = (path: string, options?: RequestInit): Promise<Response> => {
    if (path === "/api/v1/entities/contacts?sync=1&limit=100") return Promise.resolve(Response.json(fixture));
    if (path === "/api/v1/entities/friends/requests") return Promise.resolve(Response.json({
      has: { "friendConnections:requests": [] },
      object: { friendConnections: {} },
    }));
    if (path === "/api/v1/entities/friends") return new Promise(resolve => {
      calls.push({ resolve, signal: options?.signal ?? undefined });
    });
    throw new Error("Unexpected fixture request: " + path);
  };
  let refresh!: () => Promise<void>;
  let commits = 0;
  function Probe() {
    const data = useContactData({
      session, sessionRef, apiFetch, setStatus: () => {}, setNotice: () => {},
    } as AppDataContext);
    useLayoutEffect(() => { refresh = data.refreshFriendConnections; commits++; });
    return <span data-metadata={JSON.stringify(data.contactMetadata)}>{data.friends.map(friend => friend.id + ":" + friend.online).join(",")}</span>;
  }
  async function renderSession() {
    await act(async () => root.render(
      <EntityStoreContext.Provider value={store}><Probe /></EntityStoreContext.Provider>,
    ));
    await act(async () => { await refresh(); });
  }
  await renderSession();
  expect(host.textContent).toBe("4:false");
  function sendUpdate(update: Record<string, unknown>) {
    window.dispatchEvent(new CustomEvent("chatnet:realtime-update", {
      detail: { sessionId: session.sessionId, data: JSON.stringify(update) },
    }));
  }
  function event() { sendUpdate({ type: "presence.changed" }); }
  let mounted = true;
  async function unmount() {
    if (!mounted) return;
    mounted = false;
    await act(async () => root.unmount());
    store.dispose();
  }
  async function dispose() {
    await unmount();
    host.remove();
    flag.IS_REACT_ACT_ENVIRONMENT = previous;
  }
  async function switchSession(sessionId: string) {
    const previousStore = store;
    store = new EntityStore();
    session = { sessionId } as Session;
    sessionRef.current = session;
    await renderSession();
    previousStore.dispose();
  }
  return { host, calls, event, sendUpdate, switchSession, unmount, dispose, commitCount: () => commits };
}

it.each([1, 20, 100, 1000])("coalesces %i presence events while a read is pending", async (count) => {
  const fixture = await mountContacts();
  try {
    await act(async () => { for (let i = 0; i < count; i++) fixture.event(); });
    expect(fixture.calls).toHaveLength(1);
    await act(async () => fixture.calls[0].resolve(presence(count === 1)));
    if (count > 1) {
      expect(fixture.calls).toHaveLength(2);
      await act(async () => fixture.calls[1].resolve(presence(true)));
    }
    expect(fixture.host.textContent).toBe("4:true");
    expect(fixture.calls).toHaveLength(count === 1 ? 1 : 2);
  } finally {
    await fixture.dispose();
  }
});

it("recovers a failed read only when a newer presence event is queued", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => { fixture.event(); fixture.event(); });
    expect(fixture.calls).toHaveLength(1);
    await act(async () => fixture.calls[0].resolve(Response.json({}, { status: 503 })));
    expect(fixture.calls).toHaveLength(2);
    expect(fixture.host.textContent).toBe("4:false");
    await act(async () => fixture.calls[1].resolve(presence(true)));
    expect(fixture.host.textContent).toBe("4:true");
    expect(fixture.calls).toHaveLength(2);
  } finally {
    await fixture.dispose();
  }
});

it("aborts a presence read on unmount and never starts its queued follow-up", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => { fixture.event(); fixture.event(); });
    expect(fixture.calls).toHaveLength(1);
    await fixture.unmount();
    expect(fixture.calls[0].signal?.aborted).toBe(true);
    // Intentionally resolve even though the fake transport ignored abort.
    await act(async () => fixture.calls[0].resolve(presence(true)));
    expect(fixture.calls).toHaveLength(1);
  } finally {
    await fixture.dispose();
  }
});

it("does not retry a failed read without a new event", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.event());
    await act(async () => fixture.calls[0].resolve(Response.json({}, { status: 503 })));
    expect(fixture.calls).toHaveLength(1);
    expect(fixture.host.textContent).toBe("4:false");
    await act(async () => fixture.event());
    await act(async () => fixture.calls[1].resolve(presence(true)));
    expect(fixture.calls).toHaveLength(2);
    expect(fixture.host.textContent).toBe("4:true");
  } finally {
    await fixture.dispose();
  }
});

it("ignores late presence results when the original session is revisited", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => { fixture.event(); fixture.event(); });
    expect(fixture.calls).toHaveLength(1);
    await fixture.switchSession("other-session");
    expect(fixture.calls[0].signal?.aborted).toBe(true);
    await fixture.switchSession("presence-fixture");
    await act(async () => fixture.event());
    expect(fixture.calls).toHaveLength(2);
    await act(async () => fixture.calls[1].resolve(presence(true)));
    expect(fixture.host.textContent).toBe("4:true");
    await act(async () => fixture.calls[0].resolve(presence(false)));
    expect(fixture.host.textContent).toBe("4:true");
    expect(fixture.calls).toHaveLength(2);
  } finally {
    await fixture.dispose();
  }
});

it("identical presence responses do not republish the unchanged projection", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.event());
    await act(async () => fixture.calls[0].resolve(presence(true)));
    expect(fixture.host.textContent).toBe("4:true");
    const before = fixture.commitCount();
    for (let i = 0; i < 10; i++) {
      await act(async () => fixture.event());
      await act(async () => fixture.calls[i + 1].resolve(presence(true)));
    }
    expect(fixture.calls).toHaveLength(11);
    expect(fixture.host.textContent).toBe("4:true");
    expect(fixture.commitCount()).toBe(before);
    await act(async () => fixture.event());
    await act(async () => fixture.calls[11].resolve(presence(false)));
    expect(fixture.host.textContent).toBe("4:false");
    expect(fixture.commitCount()).toBeGreaterThan(before);
  } finally {
    await fixture.dispose();
  }
});

it("presence completion preserves newer metadata and does not restore removed contacts", async () => {
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.event());
    await act(async () => fixture.sendUpdate({
      type: "contacts.changed", revision: 2, entities: {
        schema: "chatnet.entities.v1",
        object: {contact: {4: {id: 4, version: 3, nickname: "Updated", note: "Note", favorite: true}}},
        changes: {"contact:all": {append: []}}, meta: {revisions: {"contact:all": 2}},
      },
    }));
    const metadata = fixture.host.querySelector("span")!.getAttribute("data-metadata");
    expect(JSON.parse(metadata!)[4]).toEqual({nickname: "Updated", note: "Note", favorite: true});
    await act(async () => fixture.calls[0].resolve(presence(true)));
    expect(fixture.host.textContent).toBe("4:true");
    expect(fixture.host.querySelector("span")!.getAttribute("data-metadata")).toBe(metadata);

    await act(async () => fixture.event());
    await act(async () => fixture.sendUpdate({
      type: "contacts.changed", revision: 3, entities: {
        schema: "chatnet.entities.v1", object: {}, has: {"contact:all": []},
        removed: {contact: [{id: 4, version: 4}]}, meta: {revisions: {"contact:all": 3}},
      },
    }));
    expect(fixture.host.textContent).toBe("");
    expect(fixture.host.querySelector("span")!.getAttribute("data-metadata")).toBe("{}");
    await act(async () => fixture.calls[1].resolve(presence(false)));
    expect(fixture.host.textContent).toBe("");
    expect(fixture.host.querySelector("span")!.getAttribute("data-metadata")).toBe("{}");
  } finally {
    await fixture.dispose();
  }
});

it("expires the current presence locally without a request or metadata change", async () => {
  vi.useFakeTimers();
  const fixture = await mountContacts();
  try {
    const metadata = fixture.host.querySelector("span")!.getAttribute("data-metadata");
    await act(async () => fixture.event());
    await act(async () => fixture.calls[0].resolve(presence(true)));
    await act(async () => { await vi.advanceTimersByTimeAsync(59_999); });
    expect(fixture.host.textContent).toBe("4:true");
    await act(async () => { await vi.advanceTimersByTimeAsync(1); });
    expect(fixture.host.textContent).toBe("4:false");
    expect(fixture.calls).toHaveLength(1);
    expect(fixture.host.querySelector("span")!.getAttribute("data-metadata")).toBe(metadata);
    expect(vi.getTimerCount()).toBe(0);
  } finally {
    await fixture.dispose();
    vi.useRealTimers();
  }
});

it("renews the local deadline even if the presence value is unchanged", async () => {
  vi.useFakeTimers();
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.event());
    await act(async () => fixture.calls[0].resolve(presence(true)));
    await act(async () => { await vi.advanceTimersByTimeAsync(30_000); });
    await act(async () => fixture.event());
    await act(async () => fixture.calls[1].resolve(presence(true)));
    expect(vi.getTimerCount()).toBe(1);
    await act(async () => { await vi.advanceTimersByTimeAsync(59_999); });
    expect(fixture.host.textContent).toBe("4:true");
    await act(async () => { await vi.advanceTimersByTimeAsync(1); });
    expect(fixture.host.textContent).toBe("4:false");
    expect(fixture.calls).toHaveLength(2);
  } finally {
    await fixture.dispose();
    vi.useRealTimers();
  }
});

it("clears the previous session's deadline and cancels on unmount", async () => {
  vi.useFakeTimers();
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.event());
    await act(async () => fixture.calls[0].resolve(presence(true)));
    expect(vi.getTimerCount()).toBe(1);
    await fixture.switchSession("new-session");
    expect(fixture.host.textContent).toBe("4:false");
    expect(vi.getTimerCount()).toBe(0);
    await act(async () => fixture.event());
    await act(async () => fixture.calls[1].resolve(presence(true)));
    expect(vi.getTimerCount()).toBe(1);
    await fixture.unmount();
    expect(vi.getTimerCount()).toBe(0);
    await act(async () => { await vi.advanceTimersByTimeAsync(60_000); });
    expect(fixture.calls).toHaveLength(2);
  } finally {
    await fixture.dispose();
    vi.useRealTimers();
  }
});
it("schedules a normalized event's shorter deadline", async () => {
  vi.useFakeTimers();
  const fixture = await mountContacts();
  try {
    await act(async () => fixture.sendUpdate({
      type: "contacts.changed", revision: 2, entities: {
        schema: "chatnet.entities.v1", object: {},
        changes: {"contact:all": {append: []}},
        state: {"presence:4": {online: true, expiresAt: new Date(Date.now() + 4_000).toISOString()}},
        meta: {revisions: {"contact:all": 2}},
      },
    }));
    expect(fixture.host.textContent).toBe("4:true");
    await act(async () => { await vi.advanceTimersByTimeAsync(3_999); });
    expect(fixture.host.textContent).toBe("4:true");
    await act(async () => { await vi.advanceTimersByTimeAsync(1); });
    expect(fixture.host.textContent).toBe("4:false");
    expect(fixture.calls).toHaveLength(0);
  } finally {
    await fixture.dispose();
    vi.useRealTimers();
  }
});
