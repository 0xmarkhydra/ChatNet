import { feedPostIdFromPath } from "../../../shared/utils/feedPostPath";

type RouteAddress = { pathname: string; search: string; hash: string };

export function postDetailOpenContext(location: RouteAddress) {
  const params = new URLSearchParams((location.pathname === "/" || location.pathname === "/feed") ? location.search : "");
  params.delete("post");
  params.delete("tab");
  const legacyPost = new URLSearchParams(location.search).has("post");
  return {
    search: params.size ? "?" + params : "",
    state: {
      threadReturnTo: legacyPost ? undefined : location.pathname + location.search + location.hash,
      threadPushed: !legacyPost,
    },
  };
}

export function postDetailClosePlan(
  location: RouteAddress & { state?: { threadReturnTo?: unknown; threadPushed?: unknown } | null },
  mode: "back" | "replace",
) {
  const params = new URLSearchParams(location.search);
  params.delete("post");
  params.delete("tab");
  const isPostPath = feedPostIdFromPath(location.pathname) !== null;
  if (isPostPath && params.get("ref") === "share") params.delete("ref");
  if (!isPostPath && !new URLSearchParams(location.search).has("post")) return;

  const source = location.state?.threadReturnTo;
  const validSource = typeof source === 'string' && source.startsWith('/') && !source.startsWith('//') && !/[\\\u0000-\u001f\u007f]/.test(source);
  const returnTo = validSource ? source : `/${params.size ? `?${params}` : ""}${location.hash}`;
  return {
    returnTo,
    goBack: mode === "back" && validSource && location.state?.threadPushed === true,
  };
}
