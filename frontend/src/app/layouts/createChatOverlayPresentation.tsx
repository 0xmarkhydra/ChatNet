import type { ComponentProps } from "react";
import ChatShareDialogs from "../../features/chat/components/ChatShareDialogs";
import GroupInviteJoinDialog from "../../features/chat/components/GroupInviteJoinDialog";
import type { useChatPanelState } from "../../features/chat/hooks/useChatPanelState";
import type { useChatInboxRuntime } from "../../features/chat/hooks/useChatInboxRuntime";
import type { Tab } from "../../shared/types/navigation";
import type GroupCreator from "../../features/chat/components/GroupCreator";
import type { useGroupWorkspaceState } from "../../features/chat/hooks/useGroupWorkspaceState";
import type { useFriendSearch } from "../../features/contacts/hooks/useFriendSearch";

type GroupProps = ComponentProps<typeof GroupCreator>;

type ShareProps = ComponentProps<typeof ChatShareDialogs>;
type InviteProps = ComponentProps<typeof GroupInviteJoinDialog>;

type Options = Pick<ShareProps, "uploadFiles" | "onPostSent"> & Pick<InviteProps, "request" | "notify"> & {
  panel: Pick<ReturnType<typeof useChatPanelState>, "shareTarget" | "dismissShareTarget">;
  inbox: Pick<ReturnType<typeof useChatInboxRuntime>, "conversations" | "hasMoreConversations" | "conversationLoadingMore" | "loadMoreConversations" | "refreshConversations">;
  switchTab: (tab: Tab) => void;
  setTab: (tab: Tab) => void;
  selectConversation: ShareProps["onOpenConversation"];
  group: {
    ownerId: number;
    workspace: Pick<ReturnType<typeof useGroupWorkspaceState>, "newChatMode" | "setNewChatMode" | "chatCreateError" | "setChatCreateError">;
    contacts: Pick<ReturnType<typeof useFriendSearch>, "friendQuery" | "setFriendQuery">;
    friends: Array<GroupProps["friends"][number] & { status: string }>;
    createGroup: (name: string, usernames: string[]) => Promise<unknown>;
  };
};

/** Keep share and invite navigation distinct: invitations refresh the inbox before routing. */
export function createChatOverlayPresentation({ panel, inbox, switchTab, setTab, selectConversation, request, notify, uploadFiles, onPostSent, group }: Options) {
  const { ownerId, workspace, contacts, friends, createGroup } = group;
  const groupCreator: GroupProps | null = workspace.newChatMode === "group" ? {
    ownerId, friends: friends.filter(friend => friend.status === "accepted"),
    query: contacts.friendQuery, onQuery: contacts.setFriendQuery,
    onCreate: async (name, usernames) => { await createGroup(name, usernames); },
    error: workspace.chatCreateError,
    onClose: () => {
      workspace.setNewChatMode("none");
      contacts.setFriendQuery("");
      workspace.setChatCreateError("");
    },
  } : null;
  return {
    groupCreator,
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
