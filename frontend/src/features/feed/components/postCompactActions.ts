import '../styles/feed-actions.css'

/** Keep compact counters consistent across all three post actions. */
export function formatPostActionCount(count: number, locale: string): string {
  if (count < 1000) return count.toLocaleString(locale)
  return (count / 1000).toLocaleString(locale, { maximumFractionDigits: 1 }) + 'K'
}

const actionInteraction = 'disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-ring'
export const compactPostActionClassName = 'feed-compact-action inline-flex min-h-control-touch w-auto min-w-control-touch flex-none items-center justify-center gap-1.5 whitespace-nowrap rounded-ui-sm border-0 bg-transparent px-ui-2 py-0 text-muted-foreground hover:bg-background [&_svg]:size-icon-lg [&_svg]:shrink-0 [&>span:not([data-reaction-glyph])]:text-ui-label [&>span:not([data-reaction-glyph])]:font-medium ' + actionInteraction
/** Thread actions share one compact rhythm without inheriting the classic reaction styling. */
export const threadPostActionClassName = 'feed-thread-action inline-flex min-h-control-touch w-auto min-w-0 flex-none items-center justify-start gap-1.5 whitespace-nowrap rounded-full border-0 bg-transparent px-1.5 py-0 text-muted-foreground hover:bg-background [&_svg]:size-icon-md [&_svg]:shrink-0 [&>span]:text-sm [&>span]:font-normal ' + actionInteraction
