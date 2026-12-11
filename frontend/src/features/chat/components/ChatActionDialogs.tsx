import type { ComponentProps } from "react";
import ConversationActionDialog from "./ConversationActionDialog";
import MessageActionDialog from "./MessageActionDialog";
import { GroupActivityDialog } from "./GroupActivities";
import { hasConversationMembership } from "../lib/conversationMembershipLifecycle";
import { pickViewProps } from "../../../shared/utils/pickViewProps";
import type { Conversation } from "../types";
import type { useChatPanelState } from "../hooks/useChatPanelState";
import type { useChatRoomRuntime } from "../hooks/useChatRoomRuntime";
import type { useChatInboxRuntime } from "../hooks/useChatInboxRuntime";
import type { useConversationCommandRuntime } from "../hooks/useConversationCommandRuntime";
import type { useChatMutationRuntime } from "../hooks/useChatMutationRuntime";
import type { useGroupActivities } from "../hooks/useGroupActivities";
import type { useActiveChatPresentation } from "../hooks/useActiveChatPresentation";

type MessageProps = ComponentProps<typeof MessageActionDialog>;
const panelFields = ["messageActionMode", "setMessageActionId", "setReplyingTo"] as const;
const roomFields = ["pinnedMessages", "toggleMessagePin"] as const;
const mutationFields = ["editOwnMessage", "recallOwnMessage", "toggleReaction"] as const;
type Options = {
  panel: Pick<ReturnType<typeof useChatPanelState>, "activeConversationId" | "selectedChannelId" | "conversationActionId" | "conversationMenuPosition" | "setConversationActionId" | "historyActionBusy" | "groupActivityViewedId" | "groupActivityCreateKind" | "setGroupActivityCreateKind" | "setGroupActivityViewedId" | "messageActionId" | "openMessageForward" | typeof panelFields[number]>;
  room: Pick<ReturnType<typeof useChatRoomRuntime>, "messages" | "conversationListSearch" | "pinBusy" | "toggleConversationPin" | typeof roomFields[number]>;
  inbox: Pick<ReturnType<typeof useChatInboxRuntime>, "setConversationUnread" | "conversationCategories">;
  commands: Pick<ReturnType<typeof useConversationCommandRuntime>, "notificationBusyId" | "toggleConversationNotifications" | "clearSelectedConversationHistory">;
  mutations: Pick<ReturnType<typeof useChatMutationRuntime>, typeof mutationFields[number]>;
  activities: Pick<ReturnType<typeof useGroupActivities>, "create" | "vote" | "setPin">;
  presentation: Pick<ReturnType<typeof useActiveChatPresentation>, "viewedGroupActivity">;
  activeConversation: Conversation | null;
  displayConversations: Conversation[];
  revokedIds: ReadonlySet<number>;
  membershipIds: ReadonlySet<number> | null;
} & Pick<MessageProps, "session" | "copyMessageContent" | "messageCopyTarget" | "translateMessage">;

/** Dialogs share the current room/channel and verified membership, not stale cached candidates. */
export default function ChatActionDialogs(o: Options) {
  const { panel, room, inbox, commands, activities, mutations, presentation } = o;
  const categories = inbox.conversationCategories;
  const allowed = (id: number) => hasConversationMembership(id, o.revokedIds, o.membershipIds);
  const selectedConversation = panel.conversationActionId !== null && allowed(panel.conversationActionId)
    ? [o.displayConversations, room.conversationListSearch.items, categories.items].flat().find(item => item.id === panel.conversationActionId)
    : undefined;
  const activeId = panel.activeConversationId;
  const activeAllowed = activeId !== null && allowed(activeId);
  const groupId = activeAllowed && o.activeConversation?.id === activeId && o.activeConversation.type === "group" ? activeId : null;
  const selectedMessage = activeAllowed && panel.messageActionId !== null
    ? room.messages.find(item => item.id === panel.messageActionId && item.conversationId === activeId && (item.channelId || 0) === panel.selectedChannelId)
    : undefined;

  return (
    <>
      {selectedConversation && <ConversationActionDialog
        activeConversationAction={selectedConversation}
        {...pickViewProps(panel, ["conversationMenuPosition", "setConversationActionId", "historyActionBusy"])}
        {...pickViewProps(room, ["pinBusy", "toggleConversationPin"])}
        onSetUnread={inbox.setConversationUnread} notificationBusy={commands.notificationBusyId !== null}
        onToggleNotifications={commands.toggleConversationNotifications} clearSelectedConversationHistory={commands.clearSelectedConversationHistory}
        categories={categories.categories} categoryBusy={categories.busy} onAssignCategory={categories.assign}
      />}
      {groupId !== null && (panel.groupActivityCreateKind !== null || panel.groupActivityViewedId !== null) && (
        <GroupActivityDialog key={`${groupId}-${panel.groupActivityCreateKind || 'view'}-${panel.groupActivityViewedId ?? ''}`}
          kind={panel.groupActivityCreateKind} activity={presentation.viewedGroupActivity}
          onClose={() => { panel.setGroupActivityCreateKind(null); panel.setGroupActivityViewedId(null); }}
          onCreate={activities.create} onVote={activities.vote} onTogglePin={activities.setPin}
        />
      )}
      {selectedMessage && <MessageActionDialog
        activeMessageAction={selectedMessage} onForwardMessage={panel.openMessageForward}
        {...pickViewProps(panel, panelFields)} {...pickViewProps(room, roomFields)} {...pickViewProps(mutations, mutationFields)}
        {...pickViewProps(o, ["session", "copyMessageContent", "messageCopyTarget", "translateMessage"])}
      />}
    </>
  );
}
