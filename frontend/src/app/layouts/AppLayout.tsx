import type { ReactNode } from "react";
import { Link, Outlet, useMatch, useLocation } from "react-router-dom";
import { Languages } from "lucide-react";
import { useUiTranslation } from "@/shared/i18n/locale";
import { TAB_PATH, feedPostIdFromPath } from "../router/routes";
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
};

/** Shared shell: persistent sidebar, stable mobile chrome, and route content. */
export default function AppLayout({ className, activeTab, sidebar, overlays, header, beforePage, outletContext, children }: AppLayoutProps) {
  const ownProfileRoute = useMatch(TAB_PATH.profile);
  const visitorProfileRoute = useMatch("/users/:username");
  const { pathname, search } = useLocation();
  const t = useUiTranslation();
  const isInterpreter = pathname === TAB_PATH.discover && new URLSearchParams(search).get("tab") === "interpretation";
  const isProfile = activeTab === "profile" || /^\/(profile|users)(?:\/|$)/.test(pathname);
  const isPostDetail = feedPostIdFromPath(pathname) !== null;
  const shellRef = useMobileScrollChrome(activeTab);
  return (
    <main className={`${className} app-mobile:[&>.chatnet-appbar]:mt-[calc(0px_-_var(--post-header-collapse,0px))] ${isPostDetail ? "app-mobile:[&>.chatnet-appbar]:hidden! app-mobile:[&>.bottom-navigation]:hidden! app-mobile:[--bottom-nav-space:0px] app-mobile:[&>.modern-frame]:pb-0!" : ""}`} ref={shellRef}>
      {sidebar}
      {overlays}
      {!ownProfileRoute && !visitorProfileRoute && header}
      {beforePage}
      <Outlet context={outletContext} />
      {children}
      {!isInterpreter && !isProfile && <Link
        to={`${TAB_PATH.discover}?tab=interpretation`}
        aria-label={t("calls.ambientTab")}
        data-testid="global-interpretation-shortcut"
        className="interpretation-shortcut fixed z-[280] grid size-11 place-items-center rounded-full border border-primary/20 bg-primary text-primary-foreground shadow-lg outline-none transition-transform hover:scale-105 focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 right-[max(16px,env(safe-area-inset-right))] bottom-[max(24px,env(safe-area-inset-bottom))] app-mobile:bottom-[calc(var(--bottom-nav-space,80px)+16px)] [.conversation-open_&]:bottom-[calc(144px+env(safe-area-inset-bottom))]"
      >
        <Languages size={22} aria-hidden="true" />
        <span className="interpretation-shortcut-label" aria-hidden="true">{t("calls.ambientTab")}</span>
      </Link>}
    </main>
  );
}
