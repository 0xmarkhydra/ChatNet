// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { Conversation } from "../../chat";
import type { FriendConnection } from "../../contacts";
import type { PostMentionNotification } from "../../feed";
import { useNotificationPresentation } from "./useNotificationPresentation";
import { useUnreadNotificationConversations } from "./useUnreadNotificationConversations";

vi.mock("./useUnreadNotificationConversations", () => ({ useUnreadNotificationConversations: vi.fn() }));

it("counts server unread conversations rather than message totals or paged inbox", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const conversations = [{ id: 1, name: "Inbox", unreadCount: 8 } as Conversation];
  const projection = [{ id: 2, name: "Unread", unreadCount: 15 } as Conversation];
  const friendRequests = [
    { id: 3, direction: "incoming", status: "pending", username: "peer" },
    { id: 4, direction: "outgoing", status: "pending", username: "other" },
  ] as FriendConnection[];
  const postMentions: PostMentionNotification[] = [
    { id: 5, postId: 10, author: "peer", authorDisplayName: "Peer", createdAt: "2026-12-09" },
    { id: 6, postId: 10, author: "peer", authorDisplayName: "Peer", createdAt: "2026-12-09", readAt: "2026-12-09" },
  ];
  const request = vi.fn();
  let result!: ReturnType<typeof useNotificationPresentation>;
  function Probe({ mentions }: { mentions: PostMentionNotification[] }) {
    result = useNotificationPresentation({ sessionId: "A", request, conversations, active: true, friendRequests, postMentions: mentions });
    return null;
  }
  try {
    vi.mocked(useUnreadNotificationConversations).mockReturnValue(projection);
    act(() => root.render(<Probe mentions={postMentions} />));
    expect(result.notificationConversations).toBe(projection);
    expect(result.notificationItemCount).toBe(3);
    expect(result.notificationBadgeText).toBe("3");
    act(() => root.render(<Probe mentions={[]} />));
    expect(result.notificationItemCount).toBe(2);
  } finally { act(() => root.unmount()); vi.clearAllMocks(); vi.unstubAllGlobals(); }
});