import { useState, type ComponentProps } from "react";
import type ProfileQr from "../components/ProfileQr";
import type { Session } from "../../../shared/types/session";

type QrProps = ComponentProps<typeof ProfileQr>;
type Mode = QrProps["initialMode"] | null;

/** The QR dialog belongs to the authenticated profile surface, not an active tab. */
export function useProfileQrSurface(user: Session["user"], openVisitor: (username: string) => void) {
  const [mode, setQrOpen] = useState<Mode>(null);
  function overlayProps(connectUrl: () => string): QrProps | null {
    if (!mode) return null;
    return {
      username: user.username,
      displayName: user.displayName || user.username,
      url: connectUrl(),
      initialMode: mode,
      onClose: () => setQrOpen(null),
      onConnect: username => {
        setQrOpen(null);
        openVisitor(username);
      },
    };
  }
  return { setQrOpen, overlayProps };
}
