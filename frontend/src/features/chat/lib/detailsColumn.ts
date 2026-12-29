/** On wide desktops the chat is three columns: list, conversation and details.
 * The details column opens by itself there until the person closes it, and that choice is remembered on this device. */

const KEY = 'sovo-chat-details-column'
export const DETAILS_COLUMN_QUERY = '(min-width: 1360px)'

function wide() {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(DETAILS_COLUMN_QUERY).matches
}

/** Whether a newly opened conversation starts with its details column showing. */
export function detailsColumnDefault(): boolean {
  try {
    return wide() && localStorage.getItem(KEY) !== 'closed'
  } catch {
    return false
  }
}

/** Remembers the person opening or closing the column by hand (only on wide screens, where it opens by itself). */
export function rememberDetailsColumn(open: boolean) {
  try {
    if (!wide()) return
    if (open) localStorage.removeItem(KEY)
    else localStorage.setItem(KEY, 'closed')
  } catch {
    // Private mode: the column just opens by default next time.
  }
}
