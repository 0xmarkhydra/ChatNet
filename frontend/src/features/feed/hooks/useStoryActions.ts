import { saveStoryDraft, deleteStoryDraft, markStorySubmitted } from "../lib/storyDraftStorage";
import type { MediaAttachment } from "../../../shared/utils/media";
import type { Story, StoryDraft, TextStoryInput, MediaStoryInput, PendingStory } from "../types";
import { submitStory } from "../api/stories";
import { STORY_TEXT_LIMIT, storyTextLength } from "../utils/storyText";
import { selectPendingStoryView } from "../utils/selectPendingStoryView";
import { restoreStoryAfterFailedDelete } from "../utils/storyMutation";
import { type QueuedChatMessage, enqueueChatMessage, createDirectConversation, getConversationEncryptionStatus } from "../../chat";
import { userLabel } from "../../../shared/utils/userLabel";
import { type Conversation } from "../../chat";
import { useSession } from "../../../shared/context/SessionContext";
import { useApi } from "../../../shared/context/ApiContext";
import { useNotice } from "../../../shared/context/NoticeContext";
import { type SetStateAction, useMemo, useRef } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { useUiLocale, useUiTranslation } from "@/shared/i18n/locale";
import { createSessionMutationEngine } from "../../../shared/lib/mutationEngine";
import { useLatest } from "../../../shared/hooks/useLatest";
import type { Dispatch } from "react";

export type UseStoryActionsDeps = {
  refreshStories: () => Promise<void>;
  mediaUploading: "chat" | "feed" | "story" | "profile" | null;
  mediaUploadProgress: { loaded: number; total: number } | null;
  name: string;
  retryQueuedChatMessages: () => Promise<void>;
  setActiveStoryId: Dispatch<SetStateAction<number | null>>;
  setChatOnline: Dispatch<SetStateAction<boolean>>;
  setStories: Dispatch<SetStateAction<Story[]>>;
  setStoryBusy: Dispatch<SetStateAction<boolean>>;
  setStoryDraft: Dispatch<SetStateAction<StoryDraft | null>>;
  storyBusy: boolean;
  updateChatOutbox: (transform: (items: QueuedChatMessage[]) => QueuedChatMessage[]) => QueuedChatMessage[];
  uploadMediaFiles: (files: File[], scope: "chat" | "feed" | "story" | "profile") => Promise<MediaAttachment[]>;
};

export function useStoryActions({
  refreshStories,
  mediaUploading,
  mediaUploadProgress,
  name,
  retryQueuedChatMessages,
  setActiveStoryId,
  setChatOnline,
  setStories,
  setStoryBusy,
  setStoryDraft,
  storyBusy,
  updateChatOutbox,
  uploadMediaFiles,
}: UseStoryActionsDeps) {
  const { session, sessionRef } = useSession();
  const { apiFetch } = useApi();
  const { setNotice } = useNotice();
  const trUi = useUiTranslation();
  const locale = useUiLocale();
  const replyAttempt = useRef<{ identity: typeof sessionRef.current } | null>(null);
  const [pendingStory, setPendingStory] = useScopedState<PendingStory | null>(session?.sessionId ?? null, null);
  const visit = useMemo(() => ({ sessionId: session?.sessionId }), [session?.sessionId]);
  const latestVisit = useLatest(visit);
  const storyMutations = useMemo(() => createSessionMutationEngine(), []);
  const activePublishingSessions = useRef(new Set<string>());
  async function publishStory(input: MediaStoryInput | TextStoryInput, original: StoryDraft) {
    const sessionId = session?.sessionId;
    if (!sessionId || activePublishingSessions.current.has(sessionId)) return;
    activePublishingSessions.current.add(sessionId);
    const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === sessionId;
    setStoryBusy(true);
    let requestStarted = false;
    let draft = original;
    try {
      const saved = await saveStoryDraft(String(session.user.id), original);
      draft = saved;
      if (!isCurrent()) return;
      setStoryDraft(null);
      setPendingStory({ input, draft, status: "posting" });
      let body: Parameters<typeof submitStory>[1];
      if ("file" in input) {
        const [attachment] = await uploadMediaFiles([input.file], "story");
        if (!attachment) throw new Error("Không tải được tệp Story");
        body = { attachment, music: input.music };
      } else {
        body = { ...input, text: input.text.trim() };
      }
      if (!isCurrent()) return;
      const result = await storyMutations.runFeedCreate(`story:create:${sessionId}`, {
        feedScope: { accountId: session.user.id, sessionId },
        isCurrent,
        preview: () => {},
        request: async (idempotencyKey, withReplay) => {
          await markStorySubmitted(saved, true);
          if (!isCurrent()) throw new Error('Session changed');
          requestStarted = true;
          const response = await submitStory(withReplay(apiFetch), body, idempotencyKey);
          const value = (await response.json().catch(() => null)) as (Story & { error?: string }) | null;
          if ([400, 403, 413, 415, 422, 429].includes(response.status)) {
            requestStarted = false;
            await markStorySubmitted(saved, false);
            throw new Error(value?.error || trUi('feed.storyMediaFailed'));
          }
          if (!response.ok || !value?.id || ("attachment" in body ? !value.attachment : !value.text || !value.background))
            throw new Error("text" in body ? "Không đăng được tin văn bản. Vui lòng thử lại." : value?.error || "Không đăng được Story");
          return value;
        },
        commit: () => {},
        // An uncertain ACK is not retried; keep the saved draft for reconciliation.
        rollback: () => {},
      });
      await deleteStoryDraft(saved.storageKey).catch(() => undefined);
      if (!isCurrent()) return;
      setStories((current) => [
        result,
        ...current.filter((item) => item.id !== result.id),
      ]);
      setPendingStory(null);
      if ("music" in body && body.music && !result.music) setNotice(trUi("feed.storyUnconfirmedNotice"), "warning");
      else setNotice("Đã đăng Story.", "success");
    } catch (error) {
      if (isCurrent()) {
        // Once a POST was sent, a timeout/invalid ACK cannot prove that the
        // backend did not create the Story. Do not expose a blind retry.
        if (requestStarted) void refreshStories();
        setPendingStory({ input, draft, status: requestStarted ? "unconfirmed" : "failed" });
        setNotice(
          requestStarted ? trUi("feed.storyUnconfirmedNotice")
            : error instanceof Error ? error.message : "Không đăng được Story",
          requestStarted ? "warning" : "error",
        );
      }
    } finally {
      activePublishingSessions.current.delete(sessionId);
      if (isCurrent()) setStoryBusy(false);
    }
  }
  async function createStory(input: MediaStoryInput | TextStoryInput, draft: StoryDraft) {
    if (!session?.sessionId || storyBusy || activePublishingSessions.current.has(session.sessionId) || ("file" in input && mediaUploading)) return false;
    if ("text" in input) {
      const length = storyTextLength(input.text);
      if (!length || length > STORY_TEXT_LIMIT) return false;
    }
    void publishStory(input, draft);
    return true;
  }
  function retryStory() {
    if (!session?.sessionId || activePublishingSessions.current.has(session.sessionId) || !pendingStory || pendingStory.status !== "failed" || storyBusy || mediaUploading) return;
    setStoryDraft(pendingStory.draft);
    setPendingStory(null);
  }
  function cancelStory() {
    if (pendingStory?.status === "failed" || pendingStory?.status === "unconfirmed") setPendingStory(null);
  }
  async function deleteStory(story: Story) {
    if (story.author !== name || storyBusy || !window.confirm("Xóa Story này?"))
      return;
    const sessionId = session?.sessionId;
    if (!sessionId) return;
    const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === sessionId;
    setStoryBusy(true);
    try {
      await storyMutations.runOptimistic(`story:${sessionId}:${story.id}:delete`, {
        isCurrent,
        // No automatic retry of a DELETE without an idempotency contract.
        preview: () => {
          setStories(current => current.filter(item => item.id !== story.id));
          setActiveStoryId(current => current === story.id ? null : current);
        },
        request: async () => {
          const response = await apiFetch(`/api/stories/${story.id}`, { method: "DELETE" });
          if (!response.ok) throw new Error("Không xóa được Story");
        },
        commit: () => {},
        rollback: error => {
          setStories(current => restoreStoryAfterFailedDelete(current, story));
          setNotice(error instanceof Error ? error.message : "Không xóa được Story");
        },
      });
    } catch {
      // The coordinator already rolled back and displayed the error, if this
      // account visit is still current. Stale results are intentionally ignored.
    } finally {
      if (isCurrent()) setStoryBusy(false);
    }
  }
  async function replyToStory(story: Story, message: string): Promise<boolean> {
    const content = message.trim();
    const identity = sessionRef.current;
    if (!identity || !content || story.author === identity.user.username ||
        !Number.isSafeInteger(story.id) || story.id <= 0 || replyAttempt.current?.identity === identity) return false;
    const stillActive = () => Number.isFinite(Date.parse(story.expiresAt)) && Date.parse(story.expiresAt) > Date.now();
    if (!stillActive()) {
      setNotice(trUi("feed.storyEditor.unavailable"), "warning");
      return false;
    }
    const structuredReply = import.meta.env.VITE_STORY_REPLY_REFERENCE === "1";
    const text = structuredReply ? content : `↪️ ${trUi("common.ui.replyStory")} (${new Date(story.createdAt).toLocaleString(locale, {
      day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit",
    })})\n${content}`;
    if (new TextEncoder().encode(text).length > 4000) {
      setNotice(trUi("feed.storyReplyTooLong"), "warning");
      return false;
    }
    const attempt = { identity };
    replyAttempt.current = attempt;
    const isCurrent = () => latestVisit.current === visit && sessionRef.current === identity;
    try {
      // Fail closed: a new plaintext item must not be persisted before checking E2EE.
      if (!navigator.onLine) {
        setNotice(trUi("feed.storyReplyOffline"), "warning");
        return false;
      }
      const response = await createDirectConversation(apiFetch, story.author.trim().toLowerCase());
      const conversation = await response.json().catch(() => null) as Conversation | null;
      if (!isCurrent()) return false;
      if (!response.ok || !conversation || !Number.isSafeInteger(conversation.id) ||
          conversation.id <= 0 || conversation.type !== "direct" ||
          conversation.otherUsername?.toLowerCase() !== story.author.toLowerCase()) {
        setNotice(trUi("feed.storyReplyFailed"), "warning");
        return false;
      }
      const mode = await getConversationEncryptionStatus(apiFetch, conversation.id);
      if (!isCurrent()) return false;
      if (mode !== "legacy") {
        setNotice(trUi("feed.storyReplyEncrypted"), "warning");
        return false;
      }
      if (!stillActive()) {
        setNotice(trUi("feed.storyEditor.unavailable"), "warning");
        return false;
      }
      const item: QueuedChatMessage = {
        clientId: crypto.randomUUID(),
        conversationId: conversation.id,
        text,
        attachments: [],
        ...(structuredReply ? { replyToStoryId: story.id } : {}),
        createdAt: new Date().toISOString(),
        status: "queued",
      };
      const next = updateChatOutbox((items) => enqueueChatMessage(items, item));
      if (!next.some((pending) => pending.clientId === item.clientId)) {
        setNotice(trUi("feed.storyReplyQueueFailed"), "warning");
        return false;
      }
      // Queue acceptance is not a delivery ACK. Keep the viewer and background route.
      setNotice(trUi("feed.storyReplyQueued"), "info");
      if (navigator.onLine) void retryQueuedChatMessages();
      else setChatOnline(false);
      return true;
    } catch {
      if (isCurrent()) setNotice(trUi("feed.storyReplyFailed"), "warning");
      return false;
    } finally {
      if (replyAttempt.current === attempt) replyAttempt.current = null;
    }
  }
  async function shareStory(story: Story) {
    const url = story.attachment?.url;
    if (!url && !story.text) {
      setNotice("Không có đường dẫn Story để chia sẻ.");
      return;
    }
    try {
      if (navigator.share) {
        await navigator.share({
          title: "Khoảnh khắc của " + userLabel(story.authorDisplayName, story.author),
          ...(story.text ? { text: story.text } : { url }),
        });
      } else if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(story.text ?? url ?? "");
        setNotice(story.text ? "Đã sao chép nội dung Story." : "Đã sao chép liên kết media của Story (liên kết có thể hết hạn).");
      } else {
        setNotice("Trình duyệt không hỗ trợ chia sẻ liên kết Story.");
      }
    } catch (error) {
      if (!(error instanceof DOMException && error.name === "AbortError"))
        setNotice("Không thể chia sẻ Story. Vui lòng thử lại.");
    }
  }
  async function reportStory(story: Story) {
    const answer = window.prompt("Nhập lý do báo cáo Story (5–500 ký tự):");
    if (answer === null) return;
    const reason = answer.trim();
    const length = Array.from(reason).length;
    if (length < 5 || length > 500) {
      setNotice("Lý do báo cáo cần từ 5 đến 500 ký tự.");
      return;
    }
    try {
      const response = await apiFetch("/api/feed/reports", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          targetType: "story",
          targetId: story.id,
          reason,
        }),
      });
      if (!response.ok) throw new Error("Không gửi được báo cáo Story.");
      setNotice("Đã gửi báo cáo Story.");
    } catch {
      setNotice("Không thể báo cáo Story. Vui lòng thử lại.");
    }
  }

  return {
    createStory,
    pendingStory,
    pendingStoryView: selectPendingStoryView(pendingStory, mediaUploading, mediaUploadProgress),
    retryStory,
    cancelStory,
    deleteStory,
    replyToStory,
    reportStory,
    shareStory,
  };
}