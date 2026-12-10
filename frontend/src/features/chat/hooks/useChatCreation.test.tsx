// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useChatCreation } from "./useChatCreation";
import { useDirectConversations } from "./useDirectConversations";
import { useGroupCreation } from "./useGroupCreation";

vi.mock("./useDirectConversations", () => ({ useDirectConversations: vi.fn() }));
vi.mock("./useGroupCreation", () => ({ useGroupCreation: vi.fn() }));

it("shares the inbox membership and mutation lock between both creation paths", () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const options: Parameters<typeof useChatCreation>[0] = {
    inbox: {
      membershipEventSequence: { current: 7 },
      membershipSnapshot: { current: new Set([1]) },
      revokedConversationIds: { current: new Set([2]) },
      refreshConversations: vi.fn(), setConversations: vi.fn(),
    },
    workspace: { directUsername: "peer", setDirectUsername: vi.fn(), setChatCreateError: vi.fn(), setNewChatMode: vi.fn() },
    actionLocks: { current: new Set<string>() }, setActiveConversationId: vi.fn(), setDesktopSection: vi.fn(),
    setFriendQuery: vi.fn(), setFriendResults: vi.fn(), setGlobalSearch: vi.fn(), setTab: vi.fn(), setTranslations: vi.fn(),
  };
  const direct = { createDirect: vi.fn(), openDirectByUsername: vi.fn() };
  const group = { createGroup: vi.fn() };
  vi.mocked(useDirectConversations).mockReturnValue(direct);
  vi.mocked(useGroupCreation).mockReturnValue(group);
  let result!: ReturnType<typeof useChatCreation>;
  function Probe() { result = useChatCreation(options); return null; }
  try {
    act(() => root.render(<Probe />));
    expect(result).toEqual({ ...direct, ...group });
    const directDeps = vi.mocked(useDirectConversations).mock.lastCall![0];
    const groupDeps = vi.mocked(useGroupCreation).mock.lastCall![0];
    for (const deps of [directDeps, groupDeps]) {
      expect(deps.actionLocks).toBe(options.actionLocks);
      expect(deps.membershipSnapshot).toBe(options.inbox.membershipSnapshot);
      expect(deps.membershipEventSequenceRef).toBe(options.inbox.membershipEventSequence);
      expect(deps.revokedConversationIds).toBe(options.inbox.revokedConversationIds);
      expect(deps.refreshConversations).toBe(options.inbox.refreshConversations);
      expect(deps.setActiveConversationId).toBe(options.setActiveConversationId);
      expect(deps.setChatCreateError).toBe(options.workspace.setChatCreateError);
    }
    expect(directDeps.setTranslations).toBe(options.setTranslations);
    expect(directDeps.directUsername).toBe("peer");
  } finally { act(() => root.unmount()); vi.unstubAllGlobals(); vi.clearAllMocks(); }
});
