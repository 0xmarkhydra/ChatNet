import { useState, type ReactNode } from "react";
import { Outlet, useMatch, useLocation, useSearchParams } from "react-router-dom";
import InterpretationShortcut from "../../features/calls/components/InterpretationShortcut";
import LiveInterpretationModal from "../../features/calls/components/LiveInterpretationModal";
import type { CallRequest } from "../../features/calls/lib/calls";
import { TAB_PATH, feedPostIdFromPath, chatConversationIdFromPath } from "../router/routes";
import type { AppPageContext } from "../router/routePageContext";
import { useMobileScrollChrome } from "./useMobileScrollChrome";

type AppLayoutProps = {
  className: string;
  activeTab?: string;
  sidebar: ReactNode;
  overlays?: ReactNode;
  header: ReactNode;
  beforePage?: ReactNode;
  outletContext: AppPageContext;
  children?: ReactNode;
  interpretation?: { request: CallRequest; initialTarget?: string; accountId: number };
};

/** Shared shell: persistent sidebar, stable mobile chrome, and route content. */
export default function AppLayout({ className, activeTab, sidebar, overlays, header, beforePage, outletContext, children, interpretation }: AppLayoutProps) {
  const ownProfileRoute = useMatch(TAB_PATH.profile);
  const visitorProfileRoute = useMatch("/users/:username");
  const { pathname } = useLocation();
  const [params, setParams] = useSearchParams();
  const [shortcutPosition, setShortcutPosition] = useState<{ x: number; y: number } | null>(null);
  const legacyInterpreter = pathname === TAB_PATH.discover && params.get("tab") === "interpretation";
  const isInterpreter = params.get("interpretation") === "1" || legacyInterpreter;
  const changeInterpreter = (open: boolean) => {
    const next = new URLSearchParams(params);
    if (open) next.set("interpretation", "1");
    else { next.delete("interpretation"); if (legacyInterpreter) next.delete("tab"); }
    setParams(next, { replace: !open });
  };
  const isProfile = activeTab === "profile" || /^\/(profile|users)(?:\/|$)/.test(pathname);
  const isConversation = chatConversationIdFromPath(pathname) !== null || (activeTab === "chat" && className.split(/\s+/).includes("conversation-open"));
  const isPostDetail = feedPostIdFromPath(pathname) !== null;
  const shellRef = useMobileScrollChrome(activeTab);
  const showInterpreter = Boolean(isInterpreter && !isProfile && !isConversation && interpretation);
  return (
    <main className={`${className} app-mobile:[&>.chatnet-appbar]:mt-[calc(0px_-_var(--post-header-collapse,0px))] ${isPostDetail ? "app-mobile:[&>.chatnet-appbar]:hidden! app-mobile:[&>.bottom-navigation]:hidden! app-mobile:[--bottom-nav-space:0px] app-mobile:[&>.modern-frame]:pb-0!" : ""}`} ref={shellRef}>
      {sidebar}
      {overlays}
      {!ownProfileRoute && !visitorProfileRoute && !isPostDetail && header}
      {beforePage}
      <Outlet context={outletContext} />
      {children}
      {!isInterpreter && !isProfile && !isConversation && interpretation && <InterpretationShortcut onOpen={() => changeInterpreter(true)} position={shortcutPosition} onPosition={setShortcutPosition} />}
      {showInterpreter && interpretation && <LiveInterpretationModal key={interpretation.accountId} request={interpretation.request} initialTarget={interpretation.initialTarget} onClose={() => changeInterpreter(false)} />}
    </main>
  );
}