import { useCallback, useRef, type SetStateAction } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import { validGroupChannels, type GroupChannel } from "../utils/groupChannels";
import { type Message } from "../types";
import { type GroupActivityKind } from "../components/GroupActivities";
import { detailsColumnDefault } from "../lib/detailsColumn";

export type ChatShareTarget =
  | { kind: 'post'; url: string }
  | { kind: 'message'; message: Message };

export type UseChatPanelStateDeps = {
  sessionId: string | null;
  chatVisible: boolean;
};

export function useChatPanelState({
  sessionId,
  chatVisible,
}: UseChatPanelStateDeps) {
  const [activeConversationId, setActiveConversationId] = useScopedState<number | null>(sessionId, null);
  const activeConversationIdRef = useRef<number | null>(null);
  const [channelSelection, setChannelSelection] = useScopedState<{ conversationId: number | null; channelId: number }>(sessionId, { conversationId: null, channelId: 0 });
  const selectedChannelId = channelSelection.conversationId === activeConversationId ? channelSelection.channelId : 0;
  const activeChannelIdRef = useLatest(selectedChannelId);
  // UI state below belongs to one conversation (or one channel of it) and starts fresh when it changes.
  const conversationScope = JSON.stringify([sessionId, activeConversationId]);
  const channelScope = JSON.stringify([sessionId, activeConversationId, selectedChannelId]);
  const conversationDialogScope = JSON.stringify([conversationScope, chatVisible]);
  const channelDialogScope = JSON.stringify([channelScope, chatVisible]);
  const [groupMemberViewOpen, setGroupMemberViewOpen] = useScopedState(conversationScope, false);
  const [groupChannelState, setGroupChannelState] = useScopedState<{ conversationId: number | null; channels: GroupChannel[] }>(sessionId, { conversationId: null, channels: [] });
  const [groupChannelBusy, setGroupChannelBusy] = useScopedState(conversationScope, false);
  const groupChannels = groupChannelState.conversationId === activeConversationId
    ? groupChannelState.channels
    : validGroupChannels([], activeConversationId ?? 0);
  const [replyingTo, setReplyingTo] = useScopedState<Message | null>(channelScope, null);
  const [messageActionId, setMessageActionId] = useScopedState<number | null>(channelDialogScope, null);
  const [messageActionMode, setMessageActionMode] = useScopedState<'reactions' | 'actions'>(channelDialogScope, 'actions');
  const [conversationActionId, setConversationActionId] = useScopedState<number | null>(conversationDialogScope, null);
  const [conversationMenuPosition, setConversationMenuPosition] = useScopedState<{ x: number; y: number } | null>(conversationDialogScope, null);
  const [groupActivityCreateKind, setGroupActivityCreateKind] = useScopedState<GroupActivityKind | null>(conversationDialogScope, null);
  const [groupActivityViewedId, setGroupActivityViewedId] = useScopedState<number | null>(conversationDialogScope, null);
  const [sharedContentOpen, setSharedContentOpen] = useScopedState(channelScope, false);
  const [messageSearchOpen, setMessageSearchOpen] = useScopedState(channelScope, false);
  // Wide desktops show the details column next to the conversation unless the person closed it;
  // `null` means nobody chose for this conversation yet, so the screen-size default applies.
  const [detailsChoice, setDetailsChoice] = useScopedState<boolean | null>(conversationScope, null);
  const detailsDefault = activeConversationId !== null && detailsColumnDefault();
  const conversationDetailsOpen = detailsChoice ?? detailsDefault;
  const setConversationDetailsOpen = useCallback((next: SetStateAction<boolean>) => {
    setDetailsChoice(previous => typeof next === 'function' ? next(previous ?? detailsDefault) : next);
  }, [setDetailsChoice, detailsDefault]);
  const [historyActionBusy, setHistoryActionBusy] = useScopedState(`${sessionId ?? ''}:${activeConversationId ?? ''}`, false);

  const [shareTarget, setShareTarget] = useScopedState<ChatShareTarget | null>(sessionId, null);
  function openPostShare(url: string) {
    setShareTarget({ kind: 'post', url });
  }
  function openMessageForward(message: Message) {
    setShareTarget({ kind: 'message', message });
  }
  function dismissShareTarget(target: ChatShareTarget) {
    setShareTarget(current => current === target ? null : current);
  }

  return {
    shareTarget, openPostShare, openMessageForward, dismissShareTarget,
    activeConversationId, setActiveConversationId, activeConversationIdRef,
    selectedChannelId, activeChannelIdRef, groupChannels,
    conversationActionId,
    conversationDetailsOpen,
    conversationMenuPosition,
    groupActivityCreateKind,
    groupActivityViewedId,
    groupChannelBusy,
    groupMemberViewOpen,
    historyActionBusy,
    messageActionId,
    messageActionMode,
    messageSearchOpen,
    replyingTo,
    setChannelSelection,
    setConversationActionId,
    setConversationDetailsOpen,
    setConversationMenuPosition,
    setGroupActivityCreateKind,
    setGroupActivityViewedId,
    setGroupChannelBusy,
    setGroupChannelState,
    setGroupMemberViewOpen,
    setHistoryActionBusy,
    setMessageActionId,
    setMessageActionMode,
    setMessageSearchOpen,
    setReplyingTo,
    setSharedContentOpen,
    sharedContentOpen,
  };
}
