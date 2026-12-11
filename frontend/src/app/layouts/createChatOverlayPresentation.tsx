import type { ComponentProps } from "react";
import ChatShareDialogs from "../../features/chat/components/ChatShareDialogs";
import GroupInviteJoinDialog from "../../features/chat/components/GroupInviteJoinDialog";
import type { useChatPanelState } from "../../features/chat/hooks/useChatPanelState";
import type { useChatInboxRuntime } from "../../features/chat/hooks/useChatInboxRuntime";
import type { Tab } from "../../shared/types/navigation";

type ShareProps = ComponentProps<typeof ChatShareDialogs>;
type InviteProps = ComponentProps<typeof GroupInviteJoinDialog>;

type Options = Pick<ShareProps, "uploadFiles" | "onPostSent"> & Pick<InviteProps, "request" | "notify"> & {
  panel: Pick<ReturnType<typeof useChatPanelState>, "shareTarget" | "dismissShareTarget">;
  inbox: Pick<ReturnType<typeof useChatInboxRuntime>, "conversations" | "hasMoreConversations" | "conversationLoadingMore" | "loadMoreConversations" | "refreshConversations">;
  switchTab: (tab: Tab) => void;
  setTab: (tab: Tab) => void;
  selectConversation: ShareProps["onOpenConversation"];
};

/** Keep share and invite navigation distinct: invitations refresh the inbox before routing. */
export function createChatOverlayPresentation({ panel, inbox, switchTab, setTab, selectConversation, request, notify, uploadFiles, onPostSent }: Options) {
  return {
    share: <ChatShareDialogs
      target={panel.shareTarget}
      conversations={inbox.conversations}
      hasMore={inbox.hasMoreConversations}
      loadingMore={inbox.conversationLoadingMore}
      loadMore={inbox.loadMoreConversations}
      uploadFiles={uploadFiles}
      onDismiss={panel.dismissShareTarget}
      onOpenConversation={id => { switchTab("chat"); selectConversation(id); }}
      onPostSent={onPostSent}
    />,
    invite: <GroupInviteJoinDialog
      request={request}
      notify={notify}
      onJoined={async id => {
        await inbox.refreshConversations();
        setTab("chat");
        selectConversation(id);
      }}
    />,
  };
}
