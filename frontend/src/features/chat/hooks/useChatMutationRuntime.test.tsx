// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import type { Message } from "../types";
import type { QueuedChatMessage } from "../lib/chatOutbox";
import { useChatMutationRuntime } from "./useChatMutationRuntime";

const mock = vi.hoisted(() => ({ retry: vi.fn(), session: { sessionId: "A", user: { id: 10 } } }));
vi.mock("../../../shared/context/SessionContext", () => ({ useSession: () => ({ session: mock.session }) }));
vi.mock("./useChatSendAvailability", () => ({ useChatSendAvailability: () => ({ canSend: true, canSendLike: true, canSendSticker: true }) }));
vi.mock("./useOutboxDelivery", () => ({ useOutboxDelivery: () => ({ retryQueuedChatMessages: mock.retry }) }));
vi.mock("./useMessageSender", () => ({ useMessageSender: () => ({}) }));
vi.mock("./useMessageEdits", () => ({ useMessageEdits: () => ({}) }));
vi.mock("./useMessageReactions", () => ({ useMessageReactions: () => ({}) }));

it("owns reconnect, receipt reconciliation and teardown across session visits", () => {
  vi.useFakeTimers();
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  mock.retry.mockReset();
  mock.session = { sessionId: "A", user: { id: 10 } };
  const root = createRoot(document.createElement("div"));
  const makeItem = (clientId: string) => ({ clientId, conversationId: 1, status: "queued", text: "hello", attachments: [], createdAt: "2026-12-11T00:00:00Z" }) as QueuedChatMessage;
  const chatOutboxRef = { current: [makeItem("a"), makeItem("b")] };
  const updateChatOutbox = vi.fn((transform: (items: QueuedChatMessage[]) => QueuedChatMessage[]) => {
    chatOutboxRef.current = transform(chatOutboxRef.current);
    return chatOutboxRef.current;
  });
  const setChatOnline = vi.fn();
  const receipt = (clientId: string, senderId: number) => ({ id: 1, conversationId: 1, clientId, senderId }) as Message;
  function Probe({ messages }: { messages: Message[] }) {
    // Only the lifecycle inputs are real; all other mutation hooks are mocked above.
    useChatMutationRuntime({ messages, chatOutboxRef, updateChatOutbox, setChatOnline } as unknown as Parameters<typeof useChatMutationRuntime>[0]);
    return null;
  }
  const render = (messages: Message[]) => act(() => root.render(<Probe messages={messages} />));
  try {
    render([receipt("a", 10)]);
    expect(chatOutboxRef.current.map(item => item.clientId)).toEqual(["b"]);
    act(() => vi.advanceTimersByTime(250));
    expect(mock.retry).toHaveBeenCalledTimes(1);
    act(() => window.dispatchEvent(new Event("offline")));
    expect(setChatOnline).toHaveBeenCalledWith(false);
    mock.session = { sessionId: "B", user: { id: 20 } };
    render([receipt("b", 10)]);
    expect(chatOutboxRef.current.map(item => item.clientId)).toEqual(["b"]);
    render([receipt("b", 20)]);
    expect(chatOutboxRef.current).toEqual([]);
    act(() => vi.advanceTimersByTime(250));
    expect(mock.retry).toHaveBeenCalledTimes(2);
  } finally {
    act(() => root.unmount());
    act(() => vi.advanceTimersByTime(30_000));
    window.dispatchEvent(new Event("online"));
    vi.useRealTimers();
    vi.unstubAllGlobals();
  }
  expect(mock.retry).toHaveBeenCalledTimes(2);
});
