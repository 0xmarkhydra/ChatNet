import { useState } from "react";
import { resolveDesktopSection, type DesktopSection } from "./resolveDesktopSection";

/** Navigation owns transient panel selection; the current URL wins for Calls. */
export function useDesktopSectionState(pathname: string) {
  const [state, setDesktopSection] = useState<DesktopSection>(null);
  return { desktopSection: resolveDesktopSection(pathname, state), setDesktopSection };
}
