import { Navigate, useLocation } from "react-router-dom";
import PageRoute from "./PageRoute";
import { TAB_PATH, tabFromPath } from "./routes";

/** Preserve existing legacy entry points, URL fragments and navigation state. */
export default function LegacyHomeRedirect() {
  const { pathname, search, hash, state } = useLocation();
  const params = new URLSearchParams(search);
  const tab = pathname === "/feed" || pathname === "/feed/" ? "feed" : tabFromPath("/", params.get("tab"));
  if (pathname === "/" && tab === "feed" && !params.has("tab")) return <PageRoute page="feed" />;
  params.delete("tab");
  const remaining = params.toString();
  return <Navigate to={{ pathname: TAB_PATH[tab], search: remaining ? `?${remaining}` : "", hash }} state={state} replace />;
}