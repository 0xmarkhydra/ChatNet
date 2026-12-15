import '../styles/feed-actions.css'

/** Keep compact counters consistent across all three post actions. */
export function formatPostActionCount(count: number, locale: string): string {
  if (count < 1000) return count.toLocaleString(locale)
  return (count / 1000).toLocaleString(locale, { maximumFractionDigits: 1 }) + 'K'
}

const actionInteraction = 'disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-ring'
export const compactPostActionClassName = 'feed-compact-action ' + actionInteraction
/** Thread actions share one compact rhythm without inheriting the classic reaction styling. */
export const threadPostActionClassName = 'feed-thread-action ' + actionInteraction
