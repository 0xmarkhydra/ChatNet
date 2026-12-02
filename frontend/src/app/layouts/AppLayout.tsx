import type { ReactNode } from "react";
import { Outlet, useMatch, useLocation } from "react-router-dom";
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
  const { pathname } = useLocation();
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
    </main>
  );
}