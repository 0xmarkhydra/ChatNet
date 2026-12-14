/**
 * A contact card is a plain text message holding the profile connect link
 * (`/?connect=<username>`), the same contract as the profile QR and the Flutter client.
 * Older clients show a working link; this client and Flutter render it as a card.
 */
const USERNAME_RE = /^[a-zA-Z0-9][a-zA-Z0-9_.-]{1,30}[a-zA-Z0-9]$/

export function contactCardUrl(origin: string, username: string): string {
  const url = new URL('/', origin)
  url.searchParams.set('connect', username)
  return url.toString()
}

/** Returns the username only when the whole message is one connect link of this site. */
export function contactCardUsername(text: string, origin: string): string | null {
  const value = text.trim()
  if (!value || /\s/.test(value)) return null
  let url: URL
  try {
    url = new URL(value)
  } catch {
    return null
  }
  if (url.origin !== origin || url.username || url.password || url.hash) return null
  const connect = url.searchParams.getAll('connect')
  if ([...url.searchParams.keys()].length !== 1 || connect.length !== 1) return null
  return USERNAME_RE.test(connect[0]) ? connect[0] : null
}
