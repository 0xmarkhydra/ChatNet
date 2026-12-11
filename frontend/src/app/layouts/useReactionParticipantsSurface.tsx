import type { ComponentProps, ReactElement } from "react";
import { useScopedState } from "../../shared/hooks/useScopedState";
import ReactionParticipantsDialog from "../../shared/ui/ReactionParticipantsDialog";

type DialogProps = ComponentProps<typeof ReactionParticipantsDialog>;
type ReactionSource = Pick<DialogProps, "id" | "reactions">;
type ReactionTarget = Pick<DialogProps, "id" | "reactions" | "initialEmoji" | "portalContainer"> & {
  kind: "message" | "post";
};

/** Shared Chat/Feed/Profile overlay; a session change invalidates previous callbacks. */
export function useReactionParticipantsSurface(sessionId: string, request: DialogProps["request"]) {
  const [target, setTarget] = useScopedState<ReactionTarget | null>(sessionId, null);

  function openPost(post: ReactionSource, portalContainer?: HTMLElement) {
    setTarget({ kind: "post", id: post.id, reactions: post.reactions, portalContainer });
  }

  function openMessage(message: ReactionSource, initialEmoji?: string) {
    setTarget({ kind: "message", id: message.id, reactions: message.reactions, initialEmoji });
  }

  const dialog: ReactElement<DialogProps> | null = target && (
    <ReactionParticipantsDialog
      key={`${sessionId}:${target.kind}:${target.id}`}
      kind={target.kind}
      id={target.id}
      initialEmoji={target.initialEmoji}
      portalContainer={target.portalContainer}
      reactions={target.reactions}
      request={request}
      onClose={() => setTarget(null)}
    />
  );

  return { openPost, openMessage, dialog };
}
