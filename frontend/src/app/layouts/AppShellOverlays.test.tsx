// @vitest-environment jsdom
import { act, type ComponentProps } from "react";
import { createRoot } from "react-dom/client";
import { expect, it, vi } from "vitest";
import AppShellOverlays from "./AppShellOverlays";

vi.mock("../../features/profile/components/ProfileQr", () => ({
  default: ({ onClose, onConnect }: { onClose: () => void; onConnect: (username: string) => void }) => (
    <div data-overlay="qr"><button onClick={() => onConnect("friend")}>Connect</button><button onClick={onClose}>Close QR</button></div>
  ),
}));
vi.mock("../../features/chat/components/GroupCreator", () => ({
  default: ({ onClose, onCreate }: { onClose: () => void; onCreate: (name: string, usernames: string[]) => Promise<void> }) => (
    <div data-overlay="group"><button onClick={() => void onCreate("Group", ["friend"])}>Create</button><button onClick={onClose}>Close group</button></div>
  ),
}));

it("preserves overlay order, upload cancellation, and dialog callbacks", async () => {
  vi.stubGlobal("IS_REACT_ACT_ENVIRONMENT", true);
  const host = document.createElement("div");
  document.body.append(host);
  const root = createRoot(host);
  const cancel = vi.fn();
  const connect = vi.fn();
  const closeQr = vi.fn();
  const closeGroup = vi.fn();
  const createGroup = vi.fn(async () => {});
  const props: ComponentProps<typeof AppShellOverlays> = {
    qr: { username: "alice", displayName: "Alice", url: "https://example.invalid/?connect=alice", initialMode: "mine", onClose: closeQr, onConnect: connect },
    upload: { progress: { loaded: 1, total: 2 }, onCancel: cancel },
    group: { ownerId: 1, friends: [], query: "", onQuery: vi.fn(), onCreate: createGroup, onClose: closeGroup, error: "" },
  };
  try {
    await act(async () => root.render(<AppShellOverlays {...props} />));
    expect(Array.from(host.children, node => node.getAttribute("data-overlay") ?? node.getAttribute("role"))).toEqual(["qr", "status", "group"]);
    const click = (selector: string) => act(() => host.querySelector<HTMLButtonElement>(selector)?.click());
    click('[data-overlay="qr"] button');
    click('[data-overlay="qr"] button:last-child');
    click('[role="status"] button');
    click('[data-overlay="group"] button');
    click('[data-overlay="group"] button:last-child');
    expect(connect).toHaveBeenCalledWith("friend");
    expect(closeQr).toHaveBeenCalledOnce();
    expect(cancel).toHaveBeenCalledOnce();
    expect(createGroup).toHaveBeenCalledWith("Group", ["friend"]);
    expect(closeGroup).toHaveBeenCalledOnce();

    await act(async () => root.render(<AppShellOverlays {...props} qr={null} group={null} />));
    expect(host.querySelector('[data-overlay="qr"]')).toBeNull();
    expect(host.querySelector('[data-overlay="group"]')).toBeNull();
    expect(host.querySelector('[role="status"]')).not.toBeNull();
  } finally {
    act(() => root.unmount());
    host.remove();
    vi.unstubAllGlobals();
  }
});