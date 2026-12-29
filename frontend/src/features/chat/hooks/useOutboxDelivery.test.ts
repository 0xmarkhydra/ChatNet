// @vitest-environment jsdom
import { act, createElement, useEffect } from "react";
import { createRoot } from "react-dom/client";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { useOutboxDelivery, type UseOutboxDeliveryDeps } from "./useOutboxDelivery";
import type { Message } from "../types";
import type { QueuedChatMessage } from "../lib/chatOutbox";

const mocked = vi.hoisted(() => ({
  apiFetch: vi.fn(),
  postFetch: vi.fn(),
  sessionRef: {
    current: { sessionId: "old-session", user: { id: 17 } },
  } as { current: { sessionId: string; user: { id: number } } },
}));

vi.mock("../../../shared/context/ApiContext", () => ({
  useApi: () => ({ apiFetch: mocked.apiFetch }),
}));
vi.mock("../../../shared/context/SessionContext", () => ({
  useSession: () => ({ sessionRef: mocked.sessionRef }),
}));

const pending: QueuedChatMessage = {
  conversationId: 12,
  clientId: "stable-client-id",
  text: "Hello",
  attachments: [],
  createdAt: "2026-11-13T00:00:00Z",
  status: "queued",
};

async function createDelivery() {
  let outbox = [{ ...pending }];
  const setMessages = vi.fn();
  const refreshConversations = vi.fn(async () => {});
  const updateChatOutbox = vi.fn((transform: (items: QueuedChatMessage[]) => QueuedChatMessage[]) => {
    outbox = transform(outbox);
    return outbox;
  });
  const deps = {
    activeChannelIdRef: { current: 0 },
    activeConversationIdRef: { current: 12 },
    chatOutboxRef: { get current() { return outbox; } },
    chatOutboxSession: { current: "old-session" },
    messageChanges: { current: new Set<number>() },
    refreshConversations,
    retryOutboxBusyRef: { current: false },
    sendingClientIDs: { current: new Set<string>() },
    setMessages,
    updateChatOutbox,
  } as unknown as UseOutboxDeliveryDeps;
  let retry!: () => Promise<void>;
  const host = document.createElement("div");
  const root = createRoot(host);
  function Harness() {
    const { retryQueuedChatMessages } = useOutboxDelivery(deps);
    useEffect(() => { retry = retryQueuedChatMessages; }, [retryQueuedChatMessages]);
    return null;
  }
  await act(async () => { root.render(createElement(Harness)); });
  return {
    retry,
    cleanup: async () => { await act(async () => root.unmount()); },
    getOutbox: () => outbox,
    setOutbox: (next: QueuedChatMessage[]) => { outbox = next; },
    updateChatOutbox,
    setMessages,
    refreshConversations,
    deps,
  };
}

describe("outbox delivery session races", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocked.postFetch.mockReset();
    vi.stubGlobal("navigator", { onLine: true });
    vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
    mocked.sessionRef.current = { sessionId: "old-session", user: { id: 17 } };
    mocked.apiFetch.mockImplementation((path: string, init?: RequestInit) => {
      if (path.endsWith("/e2ee/status")) {
        return Promise.resolve({
          ok: true,
          json: async () => ({ mode: "legacy", epoch: 0 }),
        });
      }
      return mocked.postFetch(path, init);
    });
  });

  it("keeps the exact media and reply payload after a lost ACK and retries in queue order", async () => {
    const first: QueuedChatMessage = {
      ...pending, channelId: 8, replyToMessageId: 31,
      text: "Ảnh chuyến đi",
      attachments: [{ storageRef: "chat/fixture/photo", name: "photo.jpg", sizeBytes: 345, contentType: "image/jpeg", kind: "image" }],
    };
    const second = { ...pending, clientId: "next-client-id", text: "Tin kế tiếp", createdAt: "2026-11-13T00:00:01Z" };
    const delivery = await createDelivery();
    delivery.setOutbox([first, second]);
    const committed = new Map<string, Message>();
    const sent: unknown[] = [];
    mocked.postFetch.mockImplementation(async (_path: string, init: RequestInit) => {
      const body = JSON.parse(String(init.body));
      sent.push(body);
      if (!committed.has(body.clientId)) committed.set(body.clientId, {
        id: 100 + committed.size, conversationId: 12, senderId: 17, clientId: body.clientId,
      } as Message);
      if (sent.length === 1) throw new Error("Fixture ACK lost after commit");
      return { ok: true, json: async () => committed.get(body.clientId) };
    });
    try {
      await delivery.retry();
      expect(delivery.getOutbox()).toEqual([{ ...first, status: "unconfirmed", error: undefined }, second]);
      expect(committed.size).toBe(1);
      await delivery.retry();
      const firstBody = { text: first.text, attachments: first.attachments, clientId: first.clientId, channelId: 8, replyToMessageId: 31 };
      expect(sent).toEqual([firstBody, firstBody, { text: second.text, attachments: [], clientId: second.clientId }]);
      expect(committed.size).toBe(2);
      expect(delivery.getOutbox()).toEqual([]);
      expect(delivery.deps.retryOutboxBusyRef.current).toBe(false);
      await delivery.retry();
      expect(mocked.postFetch).toHaveBeenCalledTimes(3);
    } finally { await delivery.cleanup(); }
  });

  it.each([408, 429, 503])("retains the first queued message on HTTP %i and does not advance the queue", async status => {
    const next = { ...pending, clientId: "next-client-id" };
    const delivery = await createDelivery();
    delivery.setOutbox([pending, next]);
    mocked.postFetch.mockResolvedValue({ ok: false, status });
    try {
      await delivery.retry();
      expect(delivery.getOutbox()).toEqual([{ ...pending, status: "unconfirmed", error: undefined }, next]);
      expect(mocked.postFetch).toHaveBeenCalledTimes(1);
      expect(delivery.setMessages).not.toHaveBeenCalled();
      expect(delivery.deps.retryOutboxBusyRef.current).toBe(false);
    } finally { await delivery.cleanup(); }
  });

  it("keeps a permanently failed message visible but delivers the following valid message", async () => {
    const next = { ...pending, clientId: "next-client-id" };
    const delivery = await createDelivery();
    delivery.setOutbox([pending, next]);
    mocked.postFetch.mockResolvedValueOnce({ ok: false, status: 400, json: async () => ({ error: "Fixture invalid input" }) })
      .mockResolvedValueOnce({ ok: true, json: async () => ({ id: 55, conversationId: 12, senderId: 17, clientId: next.clientId }) });
    try {
      await delivery.retry();
      expect(delivery.getOutbox()).toEqual([{ ...pending, status: "failed", error: "Fixture invalid input" }]);
      expect(mocked.postFetch.mock.calls.map(([, init]) => JSON.parse(String(init.body)).clientId))
        .toEqual([pending.clientId, next.clientId]);
      await delivery.retry();
      expect(mocked.postFetch).toHaveBeenCalledTimes(2);
    } finally { await delivery.cleanup(); }
  });

  it("does not deliver when offline and coalesces concurrent drain requests on reconnect", async () => {
    vi.stubGlobal("navigator", { onLine: false });
    let finish!: (message: Message) => void;
    mocked.postFetch.mockResolvedValue({ ok: true, json: () => new Promise<Message>(resolve => { finish = resolve; }) });
    const delivery = await createDelivery();
    try {
      await delivery.retry();
      expect(mocked.apiFetch).not.toHaveBeenCalled();
      expect(delivery.getOutbox()).toEqual([pending]);
      vi.stubGlobal("navigator", { onLine: true });
      const first = delivery.retry();
      await vi.waitFor(() => expect(finish).toBeTypeOf("function"));
      await Promise.all(Array.from({ length: 8 }, () => delivery.retry()));
      expect(mocked.postFetch).toHaveBeenCalledTimes(1);
      finish({ id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
      await first;
      expect(delivery.getOutbox()).toEqual([]);
      expect(delivery.deps.retryOutboxBusyRef.current).toBe(false);
      expect(delivery.deps.sendingClientIDs.current.size).toBe(0);
    } finally { await delivery.cleanup(); }
  });

  it("never posts a queued plaintext message to an MLS-encrypted room", async () => {
    mocked.apiFetch.mockImplementation(async (path: string) => {
      if (path.endsWith("/e2ee/status")) return {
        ok: true, json: async () => ({ mode: "e2ee", epoch: 1 }),
      };
      throw new Error("Legacy plaintext POST must never run");
    });
    const delivery = await createDelivery();
    await delivery.retry();
    expect(delivery.getOutbox()).toEqual([
      expect.objectContaining({
        clientId: pending.clientId,
        status: "failed",
        error: expect.stringContaining("E2EE"),
      }),
    ]);
    expect(mocked.apiFetch).toHaveBeenCalledTimes(1);
    expect(delivery.setMessages).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

  it("fails closed when encryption status cannot be fetched", async () => {
    mocked.apiFetch.mockRejectedValue(new Error("offline"));
    const delivery = await createDelivery();
    await delivery.retry();
    expect(mocked.apiFetch).toHaveBeenCalledTimes(1);
    expect(delivery.getOutbox()[0].status).toBe("unconfirmed");
    expect(mocked.postFetch).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

  it("does not confirm a receipt parsed after the account switches", async () => {
    let finishBody!: (message: Message) => void;
    mocked.postFetch.mockResolvedValue({
      ok: true,
      json: () => new Promise<Message>((resolve) => { finishBody = resolve; }),
    });
    const delivery = await createDelivery();
    const task = delivery.retry();
    await vi.waitFor(() => expect(finishBody).toBeTypeOf("function"));
    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    finishBody({ id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
    await task;
    expect(delivery.getOutbox()).toEqual([pending]);
    expect(delivery.setMessages).not.toHaveBeenCalled();
    expect(delivery.refreshConversations).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

  it("does not mark a delayed 4xx response failed after the account switches", async () => {
    let finishBody!: (body: { error: string }) => void;
    mocked.postFetch.mockResolvedValue({
      ok: false,
      status: 403,
      json: () => new Promise((resolve) => { finishBody = resolve; }),
    });
    const delivery = await createDelivery();
    const task = delivery.retry();
    await vi.waitFor(() => expect(finishBody).toBeTypeOf("function"));
    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    finishBody({ error: "Forbidden" });
    await task;
    expect(delivery.getOutbox()).toEqual([pending]);
    expect(delivery.updateChatOutbox).not.toHaveBeenCalled();
    await delivery.cleanup();
  });
  it("ignores an old ACK after A → B → A reuses the same sessionId", async () => {
    let finishBody!: (message: Message) => void;
    mocked.postFetch.mockResolvedValue({
      ok: true,
      json: () => new Promise<Message>((resolve) => { finishBody = resolve; }),
    });
    const delivery = await createDelivery();
    const task = delivery.retry();
    await vi.waitFor(() => expect(finishBody).toBeTypeOf("function"));
    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    mocked.sessionRef.current = { sessionId: "old-session", user: { id: 17 } };
    finishBody({ id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
    await task;
    expect(delivery.getOutbox()).toEqual([pending]);
    expect(delivery.setMessages).not.toHaveBeenCalled();
    expect(delivery.refreshConversations).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

  it("does not fail a new A visit's queued message after a stale 4xx response", async () => {
    let finishBody!: (body: { error: string }) => void;
    mocked.postFetch.mockResolvedValue({
      ok: false,
      status: 403,
      json: () => new Promise((resolve) => { finishBody = resolve; }),
    });
    const delivery = await createDelivery();
    const task = delivery.retry();
    await vi.waitFor(() => expect(finishBody).toBeTypeOf("function"));
    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    mocked.sessionRef.current = { sessionId: "old-session", user: { id: 17 } };
    finishBody({ error: "Forbidden from old visit" });
    await task;
    expect(delivery.getOutbox()).toEqual([pending]);
    expect(delivery.updateChatOutbox).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

  it("does not release the new visit's send/retry locks when the old attempt finishes", async () => {
    const completions: Array<(message: Message) => void> = [];
    mocked.postFetch.mockImplementation(() => Promise.resolve({
      ok: true,
      json: () => new Promise<Message>(resolve => { completions.push(resolve); }),
    }));
    const delivery = await createDelivery();
    const first = delivery.retry();
    await vi.waitFor(() => expect(completions).toHaveLength(1));
    const oldLocks = delivery.deps.sendingClientIDs.current;
    expect(oldLocks.has(pending.clientId)).toBe(true);

    // App Shell creates a new lock set and resets the retry flag when accounts switch.
    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    delivery.deps.sendingClientIDs.current = new Set<string>();
    delivery.deps.retryOutboxBusyRef.current = false;
    mocked.sessionRef.current = { sessionId: "old-session", user: { id: 17 } };

    const second = delivery.retry();
    await vi.waitFor(() => expect(completions).toHaveLength(2));
    const newLocks = delivery.deps.sendingClientIDs.current;
    expect(newLocks.has(pending.clientId)).toBe(true);
    expect(delivery.deps.retryOutboxBusyRef.current).toBe(true);

    completions[0]({ id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
    await first;
    expect(newLocks.has(pending.clientId)).toBe(true);
    expect(delivery.deps.retryOutboxBusyRef.current).toBe(true);
    expect(delivery.updateChatOutbox).not.toHaveBeenCalled();

    completions[1]({ id: 56, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
    await second;
    expect(newLocks.has(pending.clientId)).toBe(false);
    expect(delivery.deps.retryOutboxBusyRef.current).toBe(false);
    expect(delivery.getOutbox()).toEqual([]);
    await delivery.cleanup();
  });

  it("releases the retry gate after a token refresh in the same visit", async () => {
    let finishBody!: (message: Message) => void;
    const receipt = { id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message;
    mocked.postFetch.mockResolvedValueOnce({
      ok: true,
      json: () => new Promise<Message>(resolve => { finishBody = resolve; }),
    }).mockResolvedValueOnce({ ok: true, json: async () => receipt });
    const delivery = await createDelivery();
    try {
      const task = delivery.retry();
      await vi.waitFor(() => expect(finishBody).toBeTypeOf("function"));
      // Refresh replaces the session object but retains the same visit-owned locks.
      mocked.sessionRef.current = { ...mocked.sessionRef.current };
      finishBody(receipt);
      await task;
      expect(delivery.getOutbox()).toEqual([pending]);
      expect(delivery.deps.retryOutboxBusyRef.current).toBe(false);
      await delivery.retry();
      expect(mocked.postFetch).toHaveBeenCalledTimes(2);
      expect(delivery.getOutbox()).toEqual([]);
    } finally {
      await delivery.cleanup();
    }
  });

  it("stops an old retry loop before sending the next account's queue", async () => {
    let finishOld!: (message: Message) => void;
    mocked.postFetch.mockResolvedValueOnce({
      ok: true,
      json: () => new Promise<Message>(resolve => { finishOld = resolve; }),
    });
    const delivery = await createDelivery();
    const oldTask = delivery.retry();
    await vi.waitFor(() => expect(finishOld).toBeTypeOf("function"));

    mocked.sessionRef.current = { sessionId: "new-session", user: { id: 22 } };
    delivery.deps.chatOutboxSession.current = "new-session";
    delivery.deps.sendingClientIDs.current = new Set<string>();
    delivery.setOutbox([{ ...pending, clientId: "new-account-client", conversationId: 29 }]);

    finishOld({ id: 55, conversationId: 12, senderId: 17, clientId: pending.clientId } as Message);
    await oldTask;

    expect(mocked.postFetch).toHaveBeenCalledTimes(1);
    expect(delivery.getOutbox()).toEqual([
      expect.objectContaining({ clientId: "new-account-client", status: "queued" }),
    ]);
    expect(delivery.updateChatOutbox).not.toHaveBeenCalled();
    await delivery.cleanup();
  });

});
