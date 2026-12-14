// @vitest-environment jsdom
import { act } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import { useAppMutationLocks } from "./useAppMutationLocks";
import { useAppConnectionStatus } from "./useAppConnectionStatus";
import { useDesktopSectionState } from "../navigation/useDesktopSectionState";
import { useProfileQrSurface } from "../../features/profile/hooks/useProfileQrSurface";

it("keeps a shared lock registry, derives desktop navigation from the URL, and owns QR and connection state for one authenticated mount", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const root = createRoot(document.createElement("div"));
  const openVisitor = vi.fn();
  const connectUrl = vi.fn(() => "https://example.test/?connect=alice");
  function useOwners(pathname: string, username: string) {
    const locks = useAppMutationLocks();
    const connection = useAppConnectionStatus();
    const navigation = useDesktopSectionState(pathname);
    const qr = useProfileQrSurface({ id: 1, username, email: "", displayName: "" }, openVisitor);
    return { locks, connection, navigation, qr };
  }
  let current!: ReturnType<typeof useOwners>;
  function Probe({ pathname, username }: { pathname: string; username: string }) {
    current = useOwners(pathname, username);
    return null;
  }
  const render = (pathname = "/chat", sessionId = "A", username = "alice") =>
    act(async () => root.render(<Probe key={sessionId} pathname={pathname} username={username} />));
  try {
    await render();
    const originalLocks = current.locks;
    originalLocks.current.add("chat:7");
    expect(current.connection.status).toBe("Đang kết nối...");
    expect(current.qr.overlayProps(connectUrl)).toBeNull();
    expect(connectUrl).not.toHaveBeenCalled();
    await act(async () => {
      current.navigation.setDesktopSection("groups");
      current.connection.setStatus("Connected");
      current.qr.setQrOpen("scan");
    });
    expect(current.locks).toBe(originalLocks);
    expect(current.locks.current.has("chat:7")).toBe(true);
    expect(current.connection.status).toBe("Connected");
    expect(current.navigation.desktopSection).toBe("groups");
    const qrProps = current.qr.overlayProps(connectUrl);
    expect(qrProps).toMatchObject({ username: "alice", displayName: "alice", initialMode: "scan", url: "https://example.test/?connect=alice" });
    await act(async () => qrProps?.onConnect("bob"));
    expect(openVisitor).toHaveBeenCalledWith("bob");
    expect(current.qr.overlayProps(connectUrl)).toBeNull();
    await render("/calls/directory");
    expect(current.navigation.desktopSection).toBe("calls");
    await act(async () => current.navigation.setDesktopSection("calls"));
    await render("/feed");
    expect(current.navigation.desktopSection).toBeNull();
    // Logout replaces the underlying set; every owner retains the same ref.
    originalLocks.current = new Set<string>();
    await render();
    expect(current.locks).toBe(originalLocks);
    expect(current.locks.current.size).toBe(0);
    await act(async () => current.qr.setQrOpen("mine"));
    expect(current.qr.overlayProps(connectUrl)?.initialMode).toBe("mine");
    // The authenticated shell is keyed by account/session in App.
    await render("/chat", "B", "bob");
    expect(current.locks).not.toBe(originalLocks);
    expect(current.locks.current.size).toBe(0);
    expect(current.qr.overlayProps(connectUrl)).toBeNull();
    expect(current.navigation.desktopSection).toBeNull();
    expect(current.connection.status).toBe("Đang kết nối...");
  } finally {
    await act(async () => root.unmount());
    vi.unstubAllGlobals();
  }
});
