import type { ApiRequest } from "../../../shared/types/api";

export type ChatLockStatus = {
  enabled: boolean;
  unlocked: boolean;
  unlockExpiresAt?: string | null;
  lockedConversationIds: number[];
};

const jsonHeaders = { "Content-Type": "application/json" };

export async function getChatLockStatus(request: ApiRequest): Promise<ChatLockStatus> {
  const res = await request("/api/chat-lock", { cache: "no-store" });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return (await res.json()) as ChatLockStatus;
}

export function setChatLockPin(
  request: ApiRequest,
  body: { pin: string; password?: string; currentPin?: string },
): Promise<Response> {
  return request("/api/chat-lock/pin", {
    method: "PUT",
    headers: jsonHeaders,
    body: JSON.stringify(body),
  });
}

export function disableChatLockPin(request: ApiRequest, password: string): Promise<Response> {
  return request("/api/chat-lock/pin", {
    method: "DELETE",
    headers: jsonHeaders,
    body: JSON.stringify({ password }),
  });
}

export function unlockChatLock(request: ApiRequest, pin: string): Promise<Response> {
  return request("/api/chat-lock/unlock", {
    method: "POST",
    headers: jsonHeaders,
    body: JSON.stringify({ pin }),
  });
}

export function lockChatLockSession(request: ApiRequest): Promise<Response> {
  return request("/api/chat-lock/lock", { method: "POST" });
}

export function setConversationLocked(
  request: ApiRequest,
  conversationId: number,
  locked: boolean,
): Promise<Response> {
  return request(`/api/conversations/${conversationId}/lock`, {
    method: locked ? "PUT" : "DELETE",
  });
}

export function sendTypingIndicator(request: ApiRequest, conversationId: number): Promise<Response> {
  return request(`/api/conversations/${conversationId}/typing`, { method: "POST" });
}
