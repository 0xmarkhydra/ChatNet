import { isDesktopBuild, desktopBridge } from "../../../platform/desktop";
import type { ManagedAccountSession } from "../types";
import { API } from "../../../shared/lib/config";
import { type Session } from "../lib/session";
import { useMemo, useRef } from "react";
import { useLatest } from "../../../shared/hooks/useLatest";
import { useSessionsPanel } from "./useSessionsPanel";
import { type ToastKind } from "../../../shared/utils/toast";
import type { RefObject } from "react";

export type UseAccountSessionsDeps = {
  logout: (revoke?: boolean, clearStorage?: boolean) => void;
  session: Session | null;
  sessionRef: RefObject<Session | null>;
  setNotice: (message: string, kind?: ToastKind) => void;
};

export function useAccountSessions({
  logout,
  session,
  sessionRef,
  setNotice,
}: UseAccountSessionsDeps) {
  const panel = useSessionsPanel({ session });
  const { managedSessions, sessionsBusy, setManagedSessions, setSessionsBusy, setSessionsError, setSessionsOpen } = panel;
  const sessionId = session?.sessionId ?? null;
  const visit = useMemo(() => ({ sessionId }), [sessionId]);
  const latestVisit = useLatest(visit);
  const isCurrent = () => latestVisit.current === visit && sessionRef.current?.sessionId === sessionId;
  // Lock the visit, not just its id: late requests must not unlock a new visit.
  const pendingSession = useRef<typeof visit | null>(null);
  async function fetchAccountSessions() {
    const current = sessionRef.current;
    if (!current || !isCurrent() || (!isDesktopBuild && !current.refreshToken) || sessionsBusy || pendingSession.current === visit)
      return;
    const identity = current.sessionId;
    pendingSession.current = visit;
    setSessionsBusy(true);
    setSessionsError("");
    try {
      let data: ManagedAccountSession[];
      if (isDesktopBuild) {
        data = await desktopBridge().auth.listSessions(identity);
      } else {
        const response = await fetch(`${API}/api/auth/sessions/list`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          cache: "no-store",
          body: JSON.stringify({ refreshToken: current.refreshToken }),
        });
        if (!response.ok) throw new Error("Không tải được phiên đăng nhập.");
        data = (await response.json()) as ManagedAccountSession[];
      }
      if (isCurrent()) {
        setManagedSessions(data);
        setSessionsOpen(true);
      }
    } catch {
      if (isCurrent()) {
        setSessionsError("Không thể tải các thiết bị. Vui lòng thử lại.");
      }
    } finally {
      if (pendingSession.current === visit) pendingSession.current = null;
      if (isCurrent()) setSessionsBusy(false);
    }
  }
  async function revokeAccountSessions(sessionID?: string) {
    const current = sessionRef.current;
    if (!current || !isCurrent() || (!isDesktopBuild && !current.refreshToken) || sessionsBusy || pendingSession.current === visit)
      return;
    const identity = current.sessionId;
    const selected = managedSessions.find((item) => item.id === sessionID);
    if (sessionID && !selected) return;
    const message = sessionID
      ? selected?.current
        ? "Bạn muốn đăng xuất khỏi thiết bị này?"
        : "Bạn muốn thu hồi phiên đăng nhập trên thiết bị đã chọn?"
      : "Bạn muốn đăng xuất tất cả thiết bị khác?";
    if (!window.confirm(message)) return;
    pendingSession.current = visit;
    setSessionsBusy(true);
    setSessionsError("");
    try {
      if (isDesktopBuild) {
        const nativeAuth = desktopBridge().auth;
        const revoked = sessionID
          ? await nativeAuth.revokeSession(identity, sessionID)
          : await nativeAuth.revokeOthers(identity);
        if (!revoked) throw new Error("Không thu hồi được phiên đăng nhập.");
      } else {
        const response = await fetch(
          `${API}/api/auth/sessions/${sessionID ? "revoke" : "revoke-others"}`,
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            cache: "no-store",
            body: JSON.stringify({
              refreshToken: current.refreshToken,
              ...(sessionID ? { sessionId: sessionID } : {}),
            }),
          },
        );
        if (!response.ok)
          throw new Error("Không thu hồi được phiên đăng nhập.");
      }
      if (!isCurrent()) return;
      if (selected?.current) {
        logout(false);
      } else {
        setManagedSessions((items) =>
          sessionID
            ? items.filter((item) => item.id !== sessionID)
            : items.filter((item) => item.current),
        );
        setNotice("Đã thu hồi phiên đăng nhập được chọn.");
      }
    } catch {
      if (isCurrent()) {
        setSessionsError("Không thu hồi được phiên. Vui lòng thử lại.");
      }
    } finally {
      if (pendingSession.current === visit) pendingSession.current = null;
      if (isCurrent()) setSessionsBusy(false);
    }
  }

  return {
    ...panel,
    fetchAccountSessions,
    revokeAccountSessions,
  };
}
