import { BrowserRouter, HashRouter } from "react-router-dom";
import type { ReactNode } from "react";
import { isDesktopBuild } from "../../platform/desktop";
import { PostMediaRouteProvider } from "../../features/feed/components/PostMediaRouteProvider";
import { AppRouteTree } from "./RouteTree";

/** The desktop app:// scheme cannot resolve deep paths through an SPA fallback. */
export default function AppRouter({ children }: { children: ReactNode }) {
  const Router = isDesktopBuild ? HashRouter : BrowserRouter;
  return <Router><PostMediaRouteProvider><AppRouteTree>{children}</AppRouteTree></PostMediaRouteProvider></Router>;
}