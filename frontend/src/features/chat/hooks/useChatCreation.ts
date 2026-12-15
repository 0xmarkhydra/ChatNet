import { useDirectConversations, type UseDirectConversationsDeps } from "./useDirectConversations";
import { useGroupCreation } from "./useGroupCreation";
import type { useChatInboxRuntime } from "./useChatInboxRuntime";
import type { useGroupWorkspaceState } from "./useGroupWorkspaceState";

type Inbox = Pick<ReturnType<typeof useChatInboxRuntime>, "membershipEventSequence" | "membershipSnapshot" | "revokedConversationIds" | "refreshConversations" | "setConversations">;
type Workspace = Pick<ReturnType<typeof useGroupWorkspaceState>, "directUsername" | "setDirectUsername" | "setChatCreateError" | "setNewChatMode">;
type Wiring = Pick<UseDirectConversationsDeps, "actionLocks" | "setActiveConversationId" | "setDesktopSection" | "setFriendQuery" | "setFriendResults" | "setGlobalSearch" | "setTab" | "setTranslations">;

/** Direct and group creation share the same membership projection and mutation lock. */
export function useChatCreation({ inbox, workspace, ...wiring }: Wiring & { inbox: Inbox; workspace: Workspace }) {
  const common = {
    actionLocks: wiring.actionLocks,
    membershipEventSequenceRef: inbox.membershipEventSequence,
    membershipSnapshot: inbox.membershipSnapshot,
    revokedConversationIds: inbox.revokedConversationIds,
    refreshConversations: inbox.refreshConversations,
    setConversations: inbox.setConversations,
    setActiveConversationId: wiring.setActiveConversationId,
    setChatCreateError: workspace.setChatCreateError,
    setFriendQuery: wiring.setFriendQuery,
    setNewChatMode: workspace.setNewChatMode,
    setTab: wiring.setTab,
  };
  const direct = useDirectConversations({
    ...common,
    directUsername: workspace.directUsername,
    setDirectUsername: workspace.setDirectUsername,
    setDesktopSection: wiring.setDesktopSection,
    setFriendResults: wiring.setFriendResults,
    setGlobalSearch: wiring.setGlobalSearch,
    setTranslations: wiring.setTranslations,
  });
  const group = useGroupCreation(common);
  return { ...direct, ...group };
}
