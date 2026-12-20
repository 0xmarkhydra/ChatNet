import { useEffect, useRef, type SetStateAction } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { type MediaAttachment, type PresignedUpload } from "../../../shared/utils/media";
import { emptyDraft, type MessageDraft } from "../types";
import { uploadPresignedFile } from "../lib/mediaUpload";
import { presignUpload, relayUpload } from "../api/media";
import { type Post } from "../../feed";
import { type Session } from "../../../shared/types/session";
import { type ToastKind } from "../../../shared/utils/toast";
import type { Dispatch, RefObject } from "react";

type MediaUploadScope = "chat" | "feed" | "story" | "profile";

type MediaUploadControllerDeps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  session: Session | null;
  sessionRef: RefObject<Session | null>;
};

export type UseMediaUploadsDeps = Omit<MediaUploadControllerDeps, "apiFetch"> & {
  activeConversationId: number | null;
  channelDraftKey: string;
  mediaUploadAbort: RefObject<AbortController | null>;
  mediaUploading: MediaUploadScope | null;
  messageAttachments: MediaAttachment[];
  messageSending: boolean;
  pendingPost: Post | null;
  postAttachments: MediaAttachment[];
  selectedChannelId: number;
  setChannelDrafts: Dispatch<SetStateAction<Record<string, MessageDraft>>>;
  uploadMediaFiles: (files: File[], scope: MediaUploadScope) => Promise<MediaAttachment[]>;
  setMessageDrafts: Dispatch<SetStateAction<Record<number, MessageDraft>>>;
  setNotice: (message: string, kind?: ToastKind) => void;
  setPostAttachments: Dispatch<SetStateAction<MediaAttachment[]>>;
};

function releaseLocalPreviews(items: Array<MediaAttachment | undefined>) {
  for (const item of items) {
    if (item?.url?.startsWith("blob:")) URL.revokeObjectURL(item.url);
  }
}

/** One upload lock and transport for Chat, Feed, Story and Profile. */
export function useMediaUploadController({ apiFetch, session, sessionRef }: MediaUploadControllerDeps) {
  const sessionId = session?.sessionId ?? null;
  const [mediaUploading, setMediaUploading] = useScopedState<MediaUploadScope | null>(sessionId, null);
  const [mediaUploadProgress, setMediaUploadProgress] = useScopedState<{ loaded: number; total: number } | null>(sessionId, null);
  const mediaUploadAbort = useRef<AbortController | null>(null);
  useEffect(() => {
    return () => {
      mediaUploadAbort.current?.abort();
      mediaUploadAbort.current = null;
    };
  }, [sessionId]);

  async function uploadMediaFiles(
    files: File[],
    scope: "chat" | "feed" | "story" | "profile",
  ) {
    if (!files.length) return [] as MediaAttachment[];
    if (!sessionId || sessionRef.current?.sessionId !== sessionId)
      throw new DOMException("Đã hủy tải tệp.", "AbortError");
    if (mediaUploadAbort.current)
      throw new Error(
        "Đang tải tệp khác. Hãy hoàn tất hoặc hủy trước khi tải tiếp.",
      );
    const controller = new AbortController();
    mediaUploadAbort.current = controller;
    const assertCurrent = () => {
      if (controller.signal.aborted || mediaUploadAbort.current !== controller || sessionRef.current?.sessionId !== sessionId)
        throw new DOMException("Đã hủy tải tệp.", "AbortError");
    };
    setMediaUploading(scope);
    const totalBytes = files.reduce((sum, file) => sum + file.size, 0);
    const loadedBytes = files.map(() => 0);
    setMediaUploadProgress({ loaded: 0, total: Math.max(1, totalBytes) });
    let lastReport = 0;

    function trackProgress(index: number, loaded: number) {
      if (controller.signal.aborted || mediaUploadAbort.current !== controller || sessionRef.current?.sessionId !== sessionId) return;
      loadedBytes[index] = Math.min(files[index].size, Math.max(0, loaded));
      const now = performance.now();
      if (loadedBytes[index] < files[index].size && now - lastReport < 120)
        return;
      lastReport = now;
      setMediaUploadProgress({
        loaded: loadedBytes.reduce((sum, value) => sum + value, 0),
        total: Math.max(1, totalBytes),
      });
    }

    try {
      const result = new Array<MediaAttachment>(files.length);
      let nextIndex = 0;
      const workerCount = Math.min(4, files.length);

      async function worker() {
        try {
          while (true) {
            assertCurrent();
            const index = nextIndex++;
            if (index >= files.length) return;

            const file = files[index];
            const contentType = file.type || "application/octet-stream";
            const presignResponse = await presignUpload(
              apiFetch,
              { scope, name: file.name, sizeBytes: file.size, contentType },
              controller.signal,
            );
            assertCurrent();
            const ticket = (await presignResponse.json().catch(() => null)) as
              | (PresignedUpload & { error?: string })
              | null;
            assertCurrent();
            if (!presignResponse.ok || !ticket?.uploadUrl) {
              throw new Error(
                ticket?.error ||
                  "Không cấp được quyền upload file. Hãy kiểm tra cấu hình S3.",
              );
            }

            await uploadPresignedFile(
              ticket.uploadUrl,
              file,
              contentType,
              controller.signal,
              (loaded) => trackProgress(index, loaded),
              {
                devFallbackUrl: import.meta.env.DEV
                  ? '/__chatnet_s3_upload?url=' + encodeURIComponent(ticket.uploadUrl)
                  : undefined,
                uploadThroughAPI: ticket.relayToken
                  ? async () => {
                      assertCurrent();
                      const response = await relayUpload(
                        apiFetch,
                        { storageRef: ticket.storageRef, relayToken: ticket.relayToken!, contentType, body: file },
                        controller.signal,
                      );
                      if (!response.ok) {
                        const data = (await response.json().catch(() => null)) as { error?: string } | null;
                        throw new Error(data?.error ||
                          'Máy chủ không thể chuyển ảnh lên S3 (HTTP ' + response.status + ').');
                      }
                    }
                  : undefined,
              },
            );
            assertCurrent();
            result[index] = {
              storageRef: ticket.storageRef,
              name: file.name,
              sizeBytes: file.size,
              contentType,
              kind: ticket.kind,
              // Pending chat media uses a local preview. Never persist/reuse
              // the raw S3 GET URL from the upload ticket.
              url: scope === "chat" ? URL.createObjectURL(file) : ticket.downloadUrl,
            };
          }
        } catch (error) {
          controller.abort();
          throw error;
        }
      }

      const outcomes = await Promise.allSettled(
        Array.from({ length: workerCount }, () => worker()),
      );
      const errors = outcomes.filter(
        (outcome): outcome is PromiseRejectedResult =>
          outcome.status === "rejected",
      );
      const firstError =
        errors.find(
          (item) =>
            !(
              item.reason instanceof DOMException &&
              item.reason.name === "AbortError"
            ),
        ) ?? errors[0];
      if (firstError) {
        // The batch is dropped, so local previews of files that did finish
        // would never be released. Their objects stay unattached on the
        // server, where the orphan sweep removes them.
        releaseLocalPreviews(result);
        throw firstError.reason;
      }
      return result;
    } finally {
      if (mediaUploadAbort.current === controller) {
        mediaUploadAbort.current = null;
        setMediaUploadProgress(null);
        if (sessionRef.current?.sessionId === sessionId)
          setMediaUploading(null);
      }
    }
  }

  function cancelUpload() {
    mediaUploadAbort.current?.abort();
  }

  function resetMediaUpload() {
    cancelUpload();
    mediaUploadAbort.current = null;
    setMediaUploading(null);
    setMediaUploadProgress(null);
  }

  return {
    mediaUploading, mediaUploadProgress, mediaUploadAbort, uploadMediaFiles, cancelUpload, resetMediaUpload,
    uploadStatus: { progress: mediaUploading ? mediaUploadProgress : null, onCancel: cancelUpload },
  };
}

export function useMediaUploads({
  activeConversationId,
  channelDraftKey,
  mediaUploadAbort,
  mediaUploading,
  messageAttachments,
  messageSending,
  pendingPost,
  postAttachments,
  selectedChannelId,
  session,
  sessionRef,
  setChannelDrafts,
  uploadMediaFiles,
  setMessageDrafts,
  setNotice,
  setPostAttachments,
}: UseMediaUploadsDeps) {
  function setMessageAttachments(update: SetStateAction<MediaAttachment[]>) {
    if (!activeConversationId) return;
    if (selectedChannelId > 0) {
      setChannelDrafts(current => {
        const previous = current[channelDraftKey] ?? emptyDraft;
        return {
          ...current,
          [channelDraftKey]: {
            ...previous,
            attachments: typeof update === 'function' ? update(previous.attachments) : update,
          },
        };
      });
      return;
    }
    setMessageDrafts((current) => {
      const previous = current[activeConversationId] ?? emptyDraft;
      return {
        ...current,
        [activeConversationId]: {
          ...previous,
          attachments:
            typeof update === "function"
              ? update(previous.attachments)
              : update,
        },
      };
    });
  }
  async function addChatFiles(files: File[]) {
    if (!files.length) return;
    if (!activeConversationId) {
      setNotice("Chọn hội thoại trước khi đính kèm tệp.", "warning");
      return;
    }
    if (mediaUploading || messageSending || mediaUploadAbort.current) {
      setNotice(
        "Hãy hoàn tất hoặc hủy tác vụ hiện tại trước khi thêm tệp.",
        "warning",
      );
      return;
    }
    const conversationId = activeConversationId;
    const channelId = selectedChannelId;
    const channelKey = channelDraftKey;
    const sessionId = session?.sessionId;
    const remaining = Math.max(0, 10 - messageAttachments.length);
    if (remaining === 0) {
      setNotice("Mỗi tin nhắn tối đa 10 file đính kèm.");
      return;
    }
    const selected = files.slice(0, remaining);
    if (selected.length < files.length)
      setNotice("Mỗi tin nhắn tối đa 10 file đính kèm.");
    try {
      const uploaded = await uploadMediaFiles(selected, "chat");
      if (sessionRef.current?.sessionId !== sessionId) return;
      if (channelId > 0) {
        setChannelDrafts(current => {
          const previous = current[channelKey] ?? emptyDraft;
          return {
            ...current,
            [channelKey]: { ...previous, attachments: [...previous.attachments, ...uploaded].slice(0, 10) },
          };
        });
      } else {
        setMessageDrafts((current) => {
          const previous = current[conversationId] ?? emptyDraft;
          return {
            ...current,
            [conversationId]: {
              ...previous,
              attachments: [...previous.attachments, ...uploaded].slice(0, 10),
            },
          };
        });
      }
    } catch (error) {
      if (sessionRef.current?.sessionId === sessionId)
        setNotice(
          error instanceof Error ? error.message : "Không upload được file",
        );
    }
  }
  async function addFeedFiles(files: File[], capturedAt?: string) {
    if (!files.length || !session || pendingPost || mediaUploading || mediaUploadAbort.current) return;
    const sessionId = session?.sessionId;
    const remaining = Math.max(0, 12 - postAttachments.length);
    if (remaining === 0) {
      setNotice("Mỗi bài viết tối đa 12 ảnh/video.");
      return;
    }
    const valid = files.filter(
      (file) => file.size > 0 && (file.type.startsWith("image/") || file.type.startsWith("video/")),
    );
    const selected = valid.slice(0, remaining);
    if (valid.length < files.length)
      setNotice("Chỉ hỗ trợ ảnh/video hợp lệ và không rỗng.");
    if (remaining < valid.length) setNotice("Mỗi bài viết tối đa 12 ảnh/video.");
    if (!selected.length) return;
    try {
      const uploaded = await uploadMediaFiles(selected, "feed");
      if (sessionRef.current?.sessionId !== sessionId) return;
      const media = capturedAt && uploaded.length === 1 && uploaded[0].kind === 'image'
        ? [{ ...uploaded[0], feedCameraCapturedAt: capturedAt }] : uploaded;
      setPostAttachments((current) => [...current, ...media].slice(0, 12));
    } catch (error) {
      if (sessionRef.current?.sessionId === sessionId)
        setNotice(
          error instanceof Error ? error.message : "Không upload được media",
        );
    }
  }

  return {
    addChatFiles,
    addFeedFiles,
    setMessageAttachments,
  };
}
