/** Keep compact counters consistent across all three post actions. */
export function formatPostActionCount(count: number, locale: string): string {
  if (count < 1000) return count.toLocaleString(locale)
  return (count / 1000).toLocaleString(locale, { maximumFractionDigits: 1 }) + 'K'
}

export const compactPostActionClassName =
  'inline-flex! w-auto! flex-none! min-w-11! min-h-control-touch! items-center! justify-center! gap-1.5! ' +
  'whitespace-nowrap rounded-ui-sm! border-0! bg-transparent! px-2! py-0! text-ui-label! font-medium! ' +
  'text-muted-foreground! hover:bg-muted! cursor-pointer disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-ring ' +
  '[&_svg]:size-icon-lg! [&_svg]:shrink-0 [&>span:not([data-reaction-glyph])]:text-ui-label!'
/** Thread actions share one compact rhythm without inheriting the classic reaction styling. */
export const threadPostActionClassName = 'inline-flex! w-auto! min-w-0! min-h-control-touch! flex-none! items-center! justify-start! gap-1.5! rounded-full! border-0! bg-transparent! px-1.5! py-0! text-sm! font-normal! hover:bg-muted! cursor-pointer disabled:opacity-50 focus-visible:outline-2 focus-visible:outline-ring [&_svg]:size-5! [&_svg]:shrink-0 [&>span]:text-sm! [&>span]:font-normal!'