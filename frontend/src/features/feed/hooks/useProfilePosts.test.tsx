// @vitest-environment jsdom
import { act, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useProfilePosts } from "./useProfilePosts";
import type { Post } from "../types";

const mocked = vi.hoisted(() => ({
  request: vi.fn(),
  session: { sessionId: "A", token: "token", user: { id: 1, username: "me" } },
}));
vi.mock("../../../shared/context/ApiContext", () => ({ useApi: () => ({ apiFetch: mocked.request }) }));
vi.mock("../../../shared/context/SessionContext", () => {
  const sessionRef = { current: mocked.session };
  return { useSession: () => ({ session: mocked.session, sessionRef }) };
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
      profilePagingBusyRef, profilePosts: posts, setProfilePosts, setProfilePostsBusy,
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
