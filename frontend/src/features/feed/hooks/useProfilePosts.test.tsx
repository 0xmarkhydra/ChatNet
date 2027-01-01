// @vitest-environment jsdom
import { act, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useProfilePosts } from "./useProfilePosts";
import { FEED_PAGE_SIZE, type Post } from "../types";
import { useScopedState } from "../../../shared/hooks/useScopedState";

const mocked = vi.hoisted(() => ({
  request: vi.fn(),
  session: { sessionId: "A", token: "token", user: { id: 1, username: "me" } },
}));
vi.mock("../../../shared/context/ApiContext", () => ({ useApi: () => ({ apiFetch: mocked.request }) }));
vi.mock("../../../shared/context/SessionContext", () => {
  const sessionRef = { current: mocked.session };
  return { useSession: () => { sessionRef.current = mocked.session; return { session: mocked.session, sessionRef }; } };
});

it("releases profile loading on route exit and ignores the invalidated response", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  mocked.request.mockReset();
  const pending: Array<(response: Response) => void> = [];
  mocked.request.mockImplementation(() => new Promise<Response>(resolve => pending.push(resolve)));
  const root = createRoot(document.createElement("div"));
  let current!: { busy: boolean; posts: Post[]; load: ReturnType<typeof useProfilePosts>["loadProfilePosts"] };
  function Probe({ visible }: { visible: boolean }) {
    const [posts, setProfilePosts] = useState<Post[]>([]);
    const [busy, setProfilePostsBusy] = useState(false);
    const [, setProfileHasMore] = useState(false);
    const [, setProfilePostsError] = useState("");
    const headingRef = useRef<HTMLHeadingElement>(null);
    const feedRevisionRef = useRef(0);
    const profileLoadSequenceRef = useRef(0);
    const profilePagingBusyRef = useRef(false);
    const { loadProfilePosts } = useProfilePosts({
      timelineVisible: visible, headingRef, feedRevisionRef, profileLoadSequenceRef,
      profilePagingBusyRef, setProfilePosts, setProfilePostsBusy,
      setProfileHasMore, setProfilePostsError,
    });
    current = { busy, posts, load: loadProfilePosts };
    return null;
  }
  const render = (visible: boolean) => act(async () => root.render(<Probe visible={visible} />));
  const deliver = (index: number, id: number) => act(async () => {
    pending[index](new Response(JSON.stringify([{ id, author: "me" }]), { status: 200 }));
  });
  try {
    await render(true);
    expect(current.busy).toBe(true);
    await render(false);
    expect(current.busy).toBe(false);
    await render(true);
    expect(pending).toHaveLength(2);
    await deliver(0, 1);
    expect(current.busy).toBe(true);
    expect(current.posts).toEqual([]);
    await deliver(1, 2);
    expect(current.busy).toBe(false);
    expect(current.posts.map(post => post.id)).toEqual([2]);
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});

const page = (top: number) => Array.from({ length: FEED_PAGE_SIZE }, (_, i) => top - i);
const response = (ids: number[], author = "me") =>
  Response.json(ids.map(id => ({ id, author, content: String(id) })));
const beforeOf = (path: string) => new URL("https://fixture.invalid" + path).searchParams.get("before");

function mount(request: (path: string) => Promise<Response>) {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  mocked.request.mockReset().mockImplementation(request);
  mocked.session = { sessionId: "A", token: "fixture", user: { id: 1, username: "me" } };
  const root = createRoot(document.createElement("div"));
  let current!: {
    posts: Post[]; busy: boolean; more: boolean; error: string;
    setPosts: (posts: Post[]) => void;
    load: ReturnType<typeof useProfilePosts>["loadProfilePosts"];
  };
  function Probe({ visible }: { visible: boolean }) {
    const scope = mocked.session.sessionId;
    const [posts, setProfilePosts] = useScopedState<Post[]>(scope, []);
    const [busy, setProfilePostsBusy] = useScopedState(scope, false);
    const [more, setProfileHasMore] = useScopedState(scope, false);
    const [error, setProfilePostsError] = useScopedState(scope, "");
    const headingRef = useRef<HTMLHeadingElement>(null);
    const feedRevisionRef = useRef(0);
    const profileLoadSequenceRef = useRef(0);
    const profilePagingBusyRef = useRef(false);
    const { loadProfilePosts } = useProfilePosts({
      timelineVisible: visible, headingRef, feedRevisionRef, profileLoadSequenceRef,
      profilePagingBusyRef, setProfilePosts, setProfilePostsBusy,
      setProfileHasMore, setProfilePostsError,
    });
    current = { posts, busy, more, error, setPosts: setProfilePosts, load: loadProfilePosts };
    return null;
  }
  return {
    get current() { return current; },
    render: (visible = true, id = "A") => {
      mocked.session = { sessionId: id, token: "fixture", user: { id: id === "A" ? 1 : 2, username: "me" } };
      return act(async () => root.render(<Probe visible={visible} />));
    },
    close: async () => {
      await act(async () => root.unmount());
      vi.unstubAllGlobals();
    },
  };
}

it("keeps the accepted cursor after local removal and retries the same page", async () => {
  const calls: Array<string | null> = [];
  let failed = false;
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before);
    if (before && !failed) { failed = true; return new Response(null, { status: 503 }); }
    return response(before ? [15, 14] : page(30));
  });
  try {
    await h.render();
    await act(async () => h.current.setPosts([]));
    await act(async () => h.current.load(true));
    expect(h.current.error).not.toBe("");
    await act(async () => h.current.load(true, true));
    expect(calls).toEqual([null, "16", "16"]);
    expect(h.current.posts.map(p => p.id)).toEqual([15, 14]);
    expect(h.current.more).toBe(false);
  } finally { await h.close(); }
});

it("uses the raw tail, deduplicates head pages and stops non-advancing cursors", async () => {
  const calls: Array<string | null> = [];
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before);
    return response(before === "20" ? [...Array(14).fill(18), 17]
      : before === "17" ? [...Array(14).fill(16), 17]
      : [...page(30).slice(0, 14), 20]);
  });
  try {
    await h.render();
    expect(h.current.posts.map(p => p.id)).toEqual(page(30).slice(0, 14));
    await act(async () => h.current.load(true));
    expect(h.current.more).toBe(true);
    await act(async () => h.current.load(true));
    expect(h.current.more).toBe(false);
    await act(async () => h.current.load(true));
    expect(calls).toEqual([null, "20", "17"]);
    expect(h.current.posts.map(p => p.id)).toEqual(page(30));
  } finally { await h.close(); }
});

it("retains a paged cursor on route reopen and resets it on explicit refresh", async () => {
  const calls: Array<string | null> = [];
  let heads = 0;
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before);
    if (!before) return response(page([45, 99, 80][heads++] ?? 80));
    return response(before === "31" ? page(30) : before === "16" ? [15] : before === "66" ? [65] : []);
  });
  try {
    await h.render();
    await act(async () => h.current.load(true));
    await act(async () => h.current.setPosts(h.current.posts.slice(0, 1)));
    await h.render(false);
    await h.render(true);
    await act(async () => h.current.load(true));
    expect(calls).toEqual([null, "31", null, "16"]);
    expect(h.current.posts.some(p => p.id === 15)).toBe(true);
    await act(async () => h.current.load(false, true));
    expect(h.current.posts.map(p => p.id)).toEqual(page(80));
    await act(async () => h.current.load(true));
    expect(calls).toEqual([null, "31", null, "16", null, "66"]);
  } finally { await h.close(); }
});

it("does not reuse a prior session cursor or accept delayed pages after A-B-A", async () => {
  const calls: Array<string | null> = [];
  let deliver: ((value: Response) => void) | undefined;
  let heads = 0;
  const h = mount(path => {
    const before = beforeOf(path); calls.push(before);
    if (before) return new Promise(resolve => { deliver = resolve; });
    return Promise.resolve(response(page([30, 60, 90][heads++] ?? 90)));
  });
  try {
    await h.render();
    await act(async () => { void h.current.load(true); });
    expect(h.current.busy).toBe(true);
    await h.render(false, "B");
    await act(async () => h.current.load(true));
    expect(h.current.posts).toEqual([]);
    await h.render(true, "A");
    await act(async () => { deliver?.(response([15])); await Promise.resolve(); });
    expect(h.current.posts.map(p => p.id)).toEqual(page(60));
    expect(calls).toEqual([null, "16", null]);
  } finally { await h.close(); }
});

it("rejects invalid rows without advancing the cursor", async () => {
  const calls: Array<string | null> = [];
  let invalid = true;
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before);
    if (!before) return response(page(30));
    if (invalid) { invalid = false; return response([15], "other"); }
    return response([15]);
  });
  try {
    await h.render();
    await act(async () => h.current.load(true));
    expect(h.current.error).not.toBe("");
    expect(h.current.posts.map(p => p.id)).toEqual(page(30));
    await act(async () => h.current.load(true));
    expect(calls).toEqual([null, "16", "16"]);
    expect(h.current.posts.map(p => p.id)).toEqual([...page(30), 15]);
  } finally { await h.close(); }
});

it("keeps the end of history across a non-forced route reopen", async () => {
  const calls: Array<string | null> = [];
  const h = mount(async path => {
    const before = beforeOf(path); calls.push(before);
    return response(before ? [15] : page(30));
  });
  try {
    await h.render();
    await act(async () => h.current.load(true));
    expect(h.current.more).toBe(false);
    await h.render(false);
    await h.render(true);
    expect(h.current.more).toBe(false);
    await act(async () => h.current.load(true));
    expect(calls).toEqual([null, "16", null]);
    expect(h.current.posts.map(p => p.id)).toEqual([...page(30), 15]);
  } finally { await h.close(); }
});

it("allows an explicit retry at the head when no cursor has been accepted", async () => {
  const calls: Array<string | null> = [];
  const h = mount(async path => {
    calls.push(beforeOf(path));
    return calls.length === 1 ? new Response(null, { status: 503 }) : response(page(30));
  });
  try {
    await h.render();
    expect(h.current.error).not.toBe("");
    await act(async () => h.current.load(true, true));
    expect(calls).toEqual([null, null]);
    expect(h.current.posts.map(p => p.id)).toEqual(page(30));
    expect(h.current.more).toBe(true);
  } finally { await h.close(); }
});
