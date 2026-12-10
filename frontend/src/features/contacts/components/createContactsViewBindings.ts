import type { ComponentProps } from "react";
import type ContactsView from "./ContactsView";
import type { useContactData } from "../hooks/useContactData";
import type { useFriendSearch } from "../hooks/useFriendSearch";
import type { useContactActions } from "../hooks/useContactActions";
import { pickViewProps } from "../../../shared/utils/pickViewProps";

type Props = ComponentProps<typeof ContactsView>;
type Data = Pick<ReturnType<typeof useContactData>, "friendRequests" | "friends" | "contactMetadata" | "friendSyncBusy" | "friendSyncSessionId" | "friendSyncError" | "refreshFriendConnections">;
type Search = Pick<ReturnType<typeof useFriendSearch>, "friendQuery" | "setFriendQuery" | "friendSearching" | "friendSearchError" | "setFriendSearchRetry" | "friendBusyIds" | "setFriendMenuId" | "friendMenuId" | "friendResults">;
type Actions = Pick<ReturnType<typeof useContactActions>, "actOnFriend" | "blockContact" | "unblockContact" | "openBlockedFriendConversation" | "reportContact" | "declineFriendRequest" | "changePersonalContact" | "removeAcceptedFriend">;
type Wiring = Pick<Props, "screen" | "onScreenChange" | "mobileSearch" | "contactSearchResults" | "friendRelationship" | "onSettings" | "openDirectByUsername" | "setFriendPreview" | "connectionUrl" | "onScanQr" | "embeddedInCalls" | "callConversations" | "onOpenCallChat">;

/** Keep contact loading, actions and view projections with the contact feature. */
export function createContactsViewBindings({ data, search, actions, sessionId, ...wiring }: Wiring & {
  data: Data; search: Search; actions: Actions; sessionId: string;
}): Props {
  return {
    ...wiring,
    ...pickViewProps(data, ["friendRequests", "friends", "contactMetadata"]),
    ...pickViewProps(search, ["friendQuery", "setFriendQuery", "friendSearching", "friendSearchError", "setFriendSearchRetry", "friendBusyIds", "setFriendMenuId", "friendMenuId"]),
    ...pickViewProps(actions, ["actOnFriend", "blockContact", "unblockContact", "reportContact", "declineFriendRequest", "changePersonalContact", "removeAcceptedFriend"]),
    onOpenBlockedChat: id => { void actions.openBlockedFriendConversation(id); },
    suggestions: search.friendResults,
    suggestionsLoading: search.friendSearching && search.friendResults.length === 0,
    suggestionsError: search.friendSearchError,
    onRetrySuggestions: () => search.setFriendSearchRetry(value => value + 1),
    friendsLoading: data.friendSyncBusy && data.friendSyncSessionId !== sessionId,
    friendsError: data.friendSyncError,
    onRetryFriends: () => void data.refreshFriendConnections(),
    callConversations: wiring.embeddedInCalls ? wiring.callConversations : undefined,
  };
}
