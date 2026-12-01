/** The same permalink is used by the router and by links shared outside the app. */
export function feedPostPath(id: number, username?: string): string {
  return username && validUsername(username) ? `/${encodeURIComponent(username)}/post/${id}` : `/feed/posts/${id}`;
}

function validUsername(username: string): boolean {
  return username.length > 0 && username.length <= 254 && username.trim() === username && username !== '.' && username !== '..' && !/[\\/\u0000-\u001f]/.test(username);
}

export function feedPostMediaPath(id: number, username: string): string {
  return feedPostPath(id, username) + '/media';
}

export function isFeedPostMediaPath(pathname: string): boolean {
  return /\/media\/?$/.test(pathname) && feedPostIdFromPath(pathname) !== null;
}

export function feedPostUsernameFromPath(pathname: string): string | null {
  const match = /^\/([^/]+)\/post\/([1-9]\d*)(?:\/media)?\/?$/.exec(pathname);
  if (!match || parsePostId(match[2]) === null) return null;
  try { const name = decodeURIComponent(match[1]); return validUsername(name) ? name : null; } catch { return null; }
}

export function feedPostIdFromPath(pathname: string): number | null {
  const match = /^\/feed\/posts\/([1-9]\d*)(?:\/media)?\/?$/.exec(pathname);
  if (match) return parsePostId(match[1]);
  if (!feedPostUsernameFromPath(pathname)) return null;
  return parsePostId(pathname.split('/')[3]);
}

/** Only links to this deployment or the public ChatNet web app can point to a local post. */
export function feedPostIdFromUrl(url: URL, currentOrigin: string): number | null {
  if (url.username || url.password ||
      (url.origin !== currentOrigin && url.origin !== "https://chat.codelocal.cloud")) return null;
  const canonicalId = feedPostIdFromPath(url.pathname);
  if (canonicalId !== null) return canonicalId;
  if (/^\/feed\/?$/.test(url.pathname) ||
      (url.pathname === "/" && url.searchParams.get("tab") === "feed")) {
    return parsePostId(url.searchParams.get("post"));
  }
  return null;
}

function parsePostId(value: string | null): number | null {
  if (!value || !/^[1-9]\d*$/.test(value)) return null;
  const id = Number(value);
  return Number.isSafeInteger(id) ? id : null;
}