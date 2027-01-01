import { useEffect, useRef, useState } from "react";
import { useScopedState } from "../../../shared/hooks/useScopedState";
import type { ApiRequest } from "../../../shared/types/api";
import type { Post } from "../types";
import { useLatest } from "../../../shared/hooks/useLatest";
import { patchPostList } from "../utils/postCacheMutation";
import { appendUniquePosts, nextLegacyPostBefore } from "../utils/feedRequestState";

const SEARCH_PAGE_SIZE = 5;

const foldVietnamese = (value: string) => value.toLocaleLowerCase('vi-VN')
  .normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');

type SearchState = {
  key: string;
  posts: Post[];
  // The transport cursor follows server pages, not locally edited results.
  before: number | null;
  loading: boolean;
  loadingMore: boolean;
  hasMore: boolean;
  error: string;
};

const emptyState: SearchState = {
  key: "",
  posts: [],
  before: null,
  loading: false,
  loadingMore: false,
  hasMore: false,
  error: "",
};

// Keep only recent queries. Active pagination is never truncated mid-visit.
function rememberSearch(cache: Record<string, SearchState>, key: string, state: SearchState) {
  const next = { ...cache };
  delete next[key];
  if (state.posts.length <= 200) next[key] = { ...state, loadingMore: false };
  while (Object.keys(next).length > 10) delete next[Object.keys(next)[0]];
  return next;
}

export function usePostSearch({
  query,
  scope,
  enabled,
  sessionId,
  request,
}: {
  query: string;
  scope: "all" | "saved" | "following" | "latest";
  enabled: boolean;
  sessionId?: string;
  request: ApiRequest;
}) {
  // The query and scope belong to the cursor. Never append a page from a previous search.
  const normalizedQuery = query.trim().toLocaleLowerCase("vi-VN");
  const key =
    sessionId && normalizedQuery
      ? JSON.stringify([sessionId, scope, normalizedQuery])
      : "";
  const currentKey = useLatest(key);
  const loadedKey = useRef<string | null>(null);
  const [cache, setCache] = useScopedState<Record<string, SearchState>>(sessionId ?? null, {});
  const requestRef = useLatest(request);
  const searchController = useRef<AbortController | null>(null);
  const pagingController = useRef<AbortController | null>(null);
  const pagingBusy = useRef(false);
  const [retryNumber, setRetryNumber] = useState(0);
  // A search and each retry owns a fresh result set. The previous query never
  // leaks into the next render, and stale request callbacks cannot update it.
  const [state, setState] = useScopedState<SearchState>(JSON.stringify([key, retryNumber]), emptyState);

  const baseUrl =
    "/api/posts?limit=" +
    SEARCH_PAGE_SIZE +
    (scope === "saved" ? "&scope=saved" : scope === "following" ? "&scope=following" : "") +
    "&q=" +
    encodeURIComponent(normalizedQuery) + '&comments=preview';

  const cached = cache[key];
  const cacheRef = useLatest(cache);
  useEffect(() => () => { loadedKey.current = null }, [key, retryNumber]);

  useEffect(() => {
    pagingController.current?.abort();
    pagingController.current = null;
    pagingBusy.current = false;
    if (!key || !enabled) return;

    const abort = new AbortController();
    searchController.current = abort;

    const visit = JSON.stringify([key, retryNumber]);
    const cachedVisit = cacheRef.current[key];
    if (cachedVisit && loadedKey.current !== visit) {
      loadedKey.current = visit;
      setState(cachedVisit);
    }
    const timer = loadedKey.current === visit ? undefined : window.setTimeout(async () => {
      try {
        const response = await requestRef.current(baseUrl, {
          signal: abort.signal,
          cache: "no-store",
        });
        if (!response.ok) throw new Error("Không thể tìm kiếm bài viết.");
        const posts = (await response.json()) as Post[];
        if (abort.signal.aborted || currentKey.current !== key) return;
        loadedKey.current = visit;
        const before = nextLegacyPostBefore(posts);
        const result = {
          key,
          posts: appendUniquePosts([], posts),
          before,
          loading: false,
          loadingMore: false,
          hasMore: posts.length === SEARCH_PAGE_SIZE && before !== null,
          error: "",
        };
        setState(result);
        setCache(previous => rememberSearch(previous, key, result));
      } catch {
        if (abort.signal.aborted || currentKey.current !== key) return;
        setState({
          ...emptyState,
          key,
          error: "Không thể tìm kiếm bài viết. Hãy thử lại.",
        });
      }
    }, 500);

    return () => {
      window.clearTimeout(timer);
      abort.abort();
      if (searchController.current === abort) searchController.current = null;
      pagingController.current?.abort();
      pagingController.current = null;
      pagingBusy.current = false;
      setState(previous => previous.loadingMore ? { ...previous, loadingMore: false } : previous);
    };
  }, [key, enabled, baseUrl, retryNumber, requestRef, currentKey, setState, cacheRef, setCache]);

  const current =
    state.key === key ? state : cached ?? { ...emptyState, loading: enabled && Boolean(key) };

  async function loadMore(retryOnError = false) {
    if (
      !enabled || !key ||
      current.key !== key ||
      pagingBusy.current ||
      !current.hasMore ||
      current.loading ||
      (current.error && !retryOnError)
    )
      return;
    const before = current.before;
    if (!before) return;
    pagingBusy.current = true;
    const abort = new AbortController();
    pagingController.current = abort;
    setState((previous) =>
      previous.key === key ? { ...previous, loadingMore: true, error: '' } : previous,
    );
    try {
      const response = await requestRef.current(baseUrl + "&before=" + before, {
        signal: abort.signal,
        cache: "no-store",
      });
      if (!response.ok) throw new Error("Không thể tải thêm kết quả.");
      const posts = (await response.json()) as Post[];
      if (abort.signal.aborted || currentKey.current !== key) return;
      const nextBefore = nextLegacyPostBefore(posts, before);
      const append = (previous: SearchState): SearchState => {
        return { ...previous, posts: appendUniquePosts(previous.posts, posts),
          before: nextBefore,
          hasMore: posts.length === SEARCH_PAGE_SIZE && nextBefore !== null, loadingMore: false, error: "" };
      };
      setState(previous => previous.key === key ? append(previous) : previous);
      setCache(previous => previous[key] ? rememberSearch(previous, key, append(previous[key])) : previous);
    } catch {
      if (!abort.signal.aborted && currentKey.current === key) {
        setState((previous) =>
          previous.key === key
            ? {
                ...previous,
                loadingMore: false,
                error: "Không thể tải thêm kết quả. Hãy thử lại.",
              }
            : previous,
        );
      }
    } finally {
      if (pagingController.current === abort) {
        pagingBusy.current = false;
        pagingController.current = null;
      }
    }
  }

  function syncPost(updated: Post) {
    setCache(previous => Object.fromEntries(Object.entries(previous).map(([cachedKey, value]) => {
      const [, cachedScope, cachedQuery] = JSON.parse(cachedKey) as [string, string, string];
      const matches = [updated.content, updated.author, updated.authorDisplayName || ''].some(text => foldVietnamese(text).includes(foldVietnamese(cachedQuery)));
      return [cachedKey, { ...value, posts: value.posts.filter(post => post.id !== updated.id || (matches && (cachedScope !== 'saved' || updated.saved))).map(post => post.id === updated.id ? updated : post) }];
    })));
    const matchesQuery = [updated.content, updated.author, updated.authorDisplayName || '']
      .some(value => foldVietnamese(value).includes(foldVietnamese(normalizedQuery)))
    setState((previous) => ({
      ...previous,
      posts: previous.posts
        .filter(post => post.id !== updated.id || (matchesQuery && (scope !== 'saved' || updated.saved)))
        .map(post => post.id === updated.id ? updated : post),
    }));
  }

  function patchPost(id: number, update: (post: Post) => Post) {
    setCache(previous => {
      let next = previous;
      for (const [k, value] of Object.entries(previous)) {
        const posts = patchPostList(value.posts, id, update);
        if (posts === value.posts) continue;
        if (next === previous) next = { ...previous };
        next[k] = { ...value, posts };
      }
      return next;
    });
    setState(previous => {
      if (previous.key !== key) return previous;
      const posts = patchPostList(previous.posts, id, update);
      return posts === previous.posts ? previous : { ...previous, posts };
    });
  }
  function removePost(id: number) {
    setCache(previous => Object.fromEntries(Object.entries(previous).map(([k, value]) => [k, { ...value, posts: value.posts.filter(post => post.id !== id) }])));
    setState((previous) => ({
      ...previous,
      posts: previous.posts.filter((post) => post.id !== id),
    }));
  }

  return {
    posts: current.posts,
    loading: current.loading,
    loadingMore: current.loadingMore,
    hasMore: current.hasMore,
    error: current.error,
    loadMore,
    retry: () => {
      if (state.key === key && state.before !== null && state.error) void loadMore(true)
      else {
        setCache(previous => { const next = { ...previous }; delete next[key]; return next; });
        setRetryNumber(previous => previous + 1);
      }
    },
    syncPost,
    patchPost,
    removePost,
  };
}
