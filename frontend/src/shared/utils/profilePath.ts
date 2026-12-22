// Root paths belong to the application, even if an existing account has this username.
const reserved = new Set([
  "travel", "chat", "contacts", "discover", "marketplace", "feed", "profile", "notifications",
  "calls", "settings", "search", "users", "posts", "stories", "api", "admin",
  "login", "register", "auth", "assets", "static", "favicon.ico", "robots.txt",
  "manifest.json", "manifest.webmanifest", "service-worker.js", "sw.js", "index.html", "offline.html", "push",
  "ambient-interpretation-playback.js", "call-audio-processor.js", "chatnet-og-hq.svg",
  "chatnet-og-v2.jpg", "chatnet-og.jpg", "default-profile-cover.jpg", "icon-maskable.svg",
  "icon.svg", "login-hero.png", "soco-mark.svg", "soco-maskable.svg",
  "__proto__", "constructor", "prototype",
]);

export function isRootProfileUsername(username: string): boolean {
  return /^[a-z0-9._-]{3,64}$/.test(username) && !reserved.has(username) && !/^\.+$/.test(username);
}

/** Profile sub-pages, Facebook style: /:username/about, /:username/settings/privacy. */
export const PROFILE_SUBPATHS = [
  "posts", "about", "friends", "photos", "videos", "travel", "places",
  "settings", "settings/edit", "settings/privacy", "settings/blocked",
] as const;
export type ProfileSubpath = typeof PROFILE_SUBPATHS[number];
const subpathPattern = "(?:/(posts|about|friends|photos|videos|travel|places|settings(?:/(?:edit|privacy|blocked))?))?";

/** Existing accounts with reserved/legacy names retain their explicit /users route. */
export function profilePath(username: string, subpath?: ProfileSubpath | null): string {
  const normalized = username.toLowerCase();
  const base = isRootProfileUsername(normalized) ? "/" + encodeURIComponent(normalized) : "/users/" + encodeURIComponent(username);
  return subpath ? base + "/" + subpath : base;
}

export function profileSubpathFromPath(pathname: string): ProfileSubpath | null {
  const match = new RegExp("^/(?:users/)?[^/]+" + subpathPattern + "/?$", "i").exec(pathname);
  const subpath = match?.[1]?.toLowerCase();
  return subpath ? subpath as ProfileSubpath : null;
}

export function profileUsernameFromPath(pathname: string): string | null {
  const legacy = new RegExp("^/users/([^/]+)" + subpathPattern + "/?$", "i").exec(pathname);
  const root = new RegExp("^/([^/]+)" + subpathPattern + "/?$", "i").exec(pathname);
  const match = legacy ?? root;
  if (!match) return null;
  try {
    const username = decodeURIComponent(match[1]);
    if (legacy) {
      return username.trim() === username && username.length > 0 && username.length <= 254 &&
        !/[\\/\u0000-\u001f\u007f]/.test(username) ? username : null;
    }
    const normalized = username.toLowerCase();
    return isRootProfileUsername(normalized) ? normalized : null;
  } catch { return null; }
}

/** Route selection only; the backend remains authoritative for edit permissions. */
export function visitorUsernameForSession(pathname: string, ownUsername?: string): string | null {
  const username = profileUsernameFromPath(pathname);
  return username && username.toLowerCase() !== ownUsername?.toLowerCase() ? username : null;
}