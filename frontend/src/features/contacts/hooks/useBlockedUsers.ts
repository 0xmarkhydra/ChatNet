import { useScopedState } from "../../../shared/hooks/useScopedState";

export function useBlockedUsers({ sessionId }: { sessionId: string }) {
  const [blockedUsers, setBlockedUsers] = useScopedState<
    Array<{ id: number; username: string; displayName: string }>
  >(sessionId, []);
  const [blockedOpen, setBlockedOpen] = useScopedState(sessionId, false);
  const [blockedBusy, setBlockedBusy] = useScopedState(sessionId, false);
  const [blockedError, setBlockedError] = useScopedState(sessionId, "");

  return {
    blockedBusy,
    blockedError,
    blockedOpen,
    blockedUsers,
    setBlockedBusy,
    setBlockedError,
    setBlockedOpen,
    setBlockedUsers,
  };
}
