import type { ApiRequest } from "../../../shared/types/api";

export type ChatLockStatus = {
  enabled: boolean;
  unlocked: boolean;
  unlockExpiresAt?: string | null;
  lockedConversationIds: number[];
};

export function getChatLockStatus(request: ApiRequest): Promise<ChatLockStatus> {
  return request("/api/chat-lock", { cache: "no-store" });
}

export function setChatLockPin(
  request: ApiRequest,
  body: { pin: string; password?: string; currentPin?: string },
) {
  return request("/api/chat-lock/pin", { method: "PUT", body });
}

export function disableChatLockPin(request: ApiRequest, password: string) {
  return request("/api/chat-lock/pin", { method: "DELETE", body: { password } });
}

export function unlockChatLock(request: ApiRequest, pin: string) {
  return request("/api/chat-lock/unlock", { method: "POST", body: { pin } });
}

export function lockChatLockSession(request: ApiRequest) {
  return request("/api/chat-lock/lock", { method: "POST" });
}

export function setConversationLocked(
  request: ApiRequest,
  conversationId: number,
  locked: boolean,
) {
  return request(`/api/conversations/${conversationId}/lock`, {
    method: locked ? "PUT" : "DELETE",
  });
}

export function sendTypingIndicator(request: ApiRequest, conversationId: number) {
  return request(`/api/conversations/${conversationId}/typing`, { method: "POST" });
}
