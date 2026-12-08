import { attachmentRequestBody, type MediaAttachment } from "../../../shared/utils/media";
import type { ApiRequest } from "../../../shared/types/api";
import type { CommentSortOrder, FeedComment } from '../types';

/** Requests for Feed comment endpoints. Callers own response handling. */

export function submitComment(
  request: ApiRequest,
  postId: number,
  content: string,
  parentId?: number,
  attachments?: MediaAttachment[],
  idempotencyKey?: string,
) {
  return request(`/api/posts/${postId}/comments`, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(idempotencyKey !== undefined ? { "Idempotency-Key": idempotencyKey } : {}) },
    body: JSON.stringify({ content, parentId, ...(attachments?.length ? { attachments: attachments.map(attachmentRequestBody) } : {}) }),
  });
}

export function changeComment(
  request: ApiRequest,
  postId: number,
  commentId: number,
  method: "PATCH" | "DELETE",
  content?: string,
) {
  return request("/api/posts/" + postId + "/comments/" + commentId, {
    method,
    ...(method === "PATCH"
      ? {
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ content }),
        }
      : {}),
  });
}

export function reportComment(request: ApiRequest, commentId: number, reason: string) {
  return request("/api/feed/reports", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      targetType: "comment",
      targetId: commentId,
      reason,
    }),
  });
}

export function changeCommentLike(
  request: ApiRequest,
  postId: number,
  commentId: number,
  liked: boolean,
) {
  return request(`/api/posts/${postId}/comments/${commentId}/like`, {
    method: liked ? "PUT" : "DELETE",
  });
}

export type CommentPage = {
  items: FeedComment[];
  totalCount: number;
  rootCount?: number;
  nextCursor?: string;
  hasMore: boolean;
  focused?: FeedComment;
};

export async function getCommentPage(request: ApiRequest, postId: number, options: { sort: CommentSortOrder; cursor?: string; root?: number; focus?: number; signal?: AbortSignal }): Promise<CommentPage> {
  const query = new URLSearchParams({ limit: '10', sort: options.sort });
  if (options.cursor) query.set('cursor', options.cursor);
  if (options.root) query.set('root', String(options.root));
  if (options.focus) query.set('focus', String(options.focus));
  const response = await request(`/api/posts/${postId}/comments?${query}`, { cache: 'no-store', signal: options.signal });
  if (!response.ok) throw new Error('comment page unavailable');
  const page = await response.json() as CommentPage;
  if (!Array.isArray(page.items) || (page.hasMore && !page.nextCursor)) throw new Error('invalid comment page');
  return page;
}