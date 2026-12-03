import type { Dispatch, SetStateAction } from "react";
import { feedPostPath, feedPostIdFromPath } from "../../../shared/utils/feedPostPath";
import { useLocation, useNavigate } from "react-router-dom";

export function usePostDetailNavigation({
  setActivePostId, resolveAuthor,
}: {
  resolveAuthor?: (id: number) => string | undefined;
  setActivePostId: Dispatch<SetStateAction<number | null>>;
}) {
  const location = useLocation();
  const navigate = useNavigate();

  function openFeedPostDetails(id: number, username?: string) {
    if (!Number.isSafeInteger(id) || id <= 0) return;
    setActivePostId(null);
    if (feedPostIdFromPath(location.pathname) === id) return;
    const params = new URLSearchParams((location.pathname === "/" || location.pathname === "/feed") ? location.search : "");
    params.delete("post");
    params.delete("tab");
    navigate({ pathname: feedPostPath(id, username ?? resolveAuthor?.(id)), search: params.size ? "?" + params : "" }, { state: { threadReturnTo: new URLSearchParams(location.search).has('post') ? undefined : location.pathname + location.search + location.hash, threadPushed: !new URLSearchParams(location.search).has('post') } });
  }

  function closeDetails(mode: 'back' | 'replace') {
    setActivePostId(null);
    const params = new URLSearchParams(location.search);
    params.delete("post");
    params.delete("tab");
    const isPostPath = feedPostIdFromPath(location.pathname) !== null;
    if (isPostPath && params.get("ref") === "share") params.delete("ref");
    if (isPostPath || new URLSearchParams(location.search).has("post")) {
      const source = location.state?.threadReturnTo;
      const validSource = typeof source === 'string' && source.startsWith('/') && !source.startsWith('//') && !/[\\\u0000-\u001f\u007f]/.test(source);
      const returnTo = validSource ? source : `/${params.size ? `?${params}` : ""}${location.hash}`;
      if (mode === 'back' && validSource && location.state?.threadPushed === true) navigate(-1);
      else navigate(returnTo, { replace: true });
      return returnTo;
    }
  }

  return { closeFeedPostDetails: () => closeDetails('back'), replaceFeedPostDetails: () => closeDetails('replace'), openFeedPostDetails };
}