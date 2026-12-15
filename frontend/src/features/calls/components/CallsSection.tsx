import CallCenter from "./CallCenter";
import { type Session } from "../../../shared/types/session";
import { type SetStateAction } from "react";
import { type FriendsScreen } from "../../contacts";
import type { Tab } from "../../../shared/types/navigation";
import type { Dispatch, ReactNode } from "react";

export type CallsSectionProps = {
  apiFetch: (path: string, init?: RequestInit) => Promise<Response>;
  contactsContent: ReactNode;
  displayConversations: { name: string; categoryId?: number; pinnedAt?: string; id: number; type: "direct" | "group"; blockedByMe?: boolean; blockedByOther?: boolean; otherUserId?: number; otherUsername?: string; memberCount: number; unreadCount: number; lastMessage: string; lastMessageAt?: string; online: boolean; createdAt: string; }[];
  friendQuery: string;
  mobileSearch?: { query: string; onQuery: (value: string) => void };
  session: Session;
  setActiveConversationId: Dispatch<SetStateAction<number | null>>;
  setContactsScreen: Dispatch<SetStateAction<FriendsScreen>>;
  setDesktopSection: Dispatch<SetStateAction<"groups" | "calls" | null>>;
  setFriendQuery: Dispatch<SetStateAction<string>>;
  switchTab: (nextTab: Tab) => void;
  targetLanguage: string;
};

export default function CallsSection({
  apiFetch,
  contactsContent,
  displayConversations,
  friendQuery,
  mobileSearch,
  session,
  setActiveConversationId,
  setContactsScreen,
  setDesktopSection,
  setFriendQuery,
  switchTab,
  targetLanguage,
}: CallsSectionProps) {
  return (
      <CallCenter
            embedded
            mobileSearch={mobileSearch}
            request={apiFetch}
            userId={session.user.id}
            token={session.token}
            conversations={displayConversations}
            targetLanguage={targetLanguage}
            directoryContent={contactsContent}
            directoryQuery={friendQuery}
            onDirectoryQueryChange={setFriendQuery}
            onDirectoryOpen={() => setContactsScreen("directory")}
            onNavigate={(destination) => { switchTab(destination); setDesktopSection(null); }}
            onOpenChat={(id) => { setDesktopSection(null); setActiveConversationId(id); }}

          />
  );
}