// Legacy unlayered `button { font: inherit }` beats text utilities, so button typography is set on a `display: contents` wrapper.
const cardShadow = 'shadow-[0_1px_2px_rgba(30,51,96,.06),0_2px_10px_rgba(30,51,96,.04)]'
const cardTitle = 'm-0 text-[length:var(--text-lg)] leading-[1.4] font-[780] text-foreground'

export const profileColumnsClass = 'profile-page-columns mx-auto mt-4 grid max-w-265 grid-cols-[minmax(260px,5fr)_minmax(0,7fr)] items-start gap-4 profile-below-940:grid-cols-[minmax(0,1fr)]'
export const profileAsideClass = 'profile-page-aside sticky top-[var(--profile-aside-top,16px)] grid min-w-0 grid-cols-[minmax(0,1fr)] gap-4 self-start profile-below-940:static'
export const profileAboutCardClass = `profile-page-about box-border min-w-0 rounded-xl border border-solid border-border-subtle bg-card p-5 profile-below-940:px-3.5 ${cardShadow} [&_h2]:m-0 [&_h2]:text-[length:var(--text-lg)] [&_h2]:leading-[1.4] [&_h2]:font-[780]`

export const profileRecentClass = `profile-page-recent box-border min-w-0 rounded-xl border border-solid border-border-subtle bg-card p-5 profile-below-940:px-3.25 ${cardShadow}`
export const profileRecentHeadingClass = 'profile-page-recent-heading mb-3.5 flex items-center justify-between gap-2'
export const profileCardTitleClass = cardTitle
export const profileRecentLinkWrapClass = 'contents text-[length:--spacing(3.75)] font-medium'
export const profileRecentLinkClass = 'inline-flex shrink-0 cursor-pointer items-center gap-0.5 border-0 bg-transparent px-0 py-0.75 text-primary'
export const profileRecentGridClass = 'profile-page-recent-grid grid grid-cols-3 gap-1 overflow-hidden rounded-[--spacing(2.5)]'
export const profileRecentTileClass = 'relative aspect-square min-w-0 cursor-pointer overflow-hidden rounded-none border-0 bg-secondary p-0 [&>img]:block [&>img]:size-full [&>img]:object-cover [&>video]:block [&>video]:size-full [&>video]:object-cover [&>svg]:absolute [&>svg]:top-1/2 [&>svg]:left-1/2 [&>svg]:-translate-1/2 [&>svg]:text-white [&>svg]:drop-shadow-[0_1px_3px_rgba(0,0,0,.67)]'

export const profilePanelClass = 'profile-page-panel flex min-w-0 flex-col gap-4'
export const profilePostFeedClass = 'profile-page-post-feed flex min-w-0 flex-col gap-0 py-3 app-mobile:py-2 [&>article]:rounded-none [&>article]:shadow-none [&>article:last-child]:border-b-0'
export const profileSubsectionClass = `profile-page-subsection box-border min-h-96.25 rounded-xl bg-card p-5 ${cardShadow} [&>h2]:m-0 [&>h2]:text-[length:var(--text-lg)] [&>h2]:leading-[1.4] [&>h2]:font-[780] [&>h2]:text-foreground [&>p]:mx-0 [&>p]:mt-2 [&>p]:mb-5.5 [&>p]:text-[length:--spacing(3.25)] [&>p]:text-muted-foreground`
export const profileBlankClass = `profile-page-blank box-border flex flex-col items-center justify-center gap-3 rounded-xl bg-card px-5 py-13.5 text-center text-muted-foreground ${cardShadow} [&>p]:m-0 [&>p]:text-[length:--spacing(3.25)] [&>p]:leading-normal`
export const profileBlankButtonWrapClass = 'contents text-[length:var(--text-xs)] font-bold'
export const profileBlankButtonClass = 'cursor-pointer rounded-[--spacing(2.5)] border-0 bg-secondary px-3.75 py-2.5 text-primary'
export const profileErrorClass = `profile-page-error box-border flex items-center justify-between gap-4 rounded-xl bg-[color-mix(in_srgb,var(--soco-danger)_6%,var(--soco-surface))] p-3.25 text-[length:--spacing(3.25)] text-danger ${cardShadow}`
export const profileErrorButtonWrapClass = 'contents font-[750]'
export const profileErrorButtonClass = 'cursor-pointer border-0 bg-transparent text-danger'

export const profileMorePostsWrapClass = 'contents text-[length:var(--text-xs)] font-bold'
export const profileMorePostsClass = 'profile-page-more-posts mt-3.75 flex min-h-10.5 w-full cursor-pointer items-center justify-center gap-2 rounded-[--spacing(2.75)] border border-solid border-border-subtle bg-secondary text-primary'

export const profileButtonWrapClass = 'contents text-[length:--spacing(3.25)] font-bold'
const actionButton = 'inline-flex min-h-10 cursor-pointer items-center justify-center gap-2 rounded-[--spacing(2.5)] border-0 whitespace-nowrap'
export const profilePrimaryClass = `profile-page-primary ${actionButton} bg-transparent bg-[image:var(--soco-gradient)] px-4 py-0 text-white hover:brightness-94 app-mobile:min-h-11`
export const profileSecondaryClass = `profile-page-secondary ${actionButton} bg-secondary px-4 py-0 text-foreground hover:brightness-94 app-mobile:min-h-11`
export const profileMoreClass = `profile-page-more ${actionButton} w-10 bg-secondary p-0 text-foreground hover:brightness-94`
export const profileInfoEditClass = `profile-page-info-edit ${actionButton} mt-6 bg-secondary px-4 py-0 text-primary`

export const profileCoverActionClass = 'profile-page-cover-action absolute right-3.5 bottom-3 z-1 inline-flex min-h-8.25 cursor-pointer items-center gap-1.75 rounded-[--spacing(2.5)] border border-solid border-border bg-card px-3 py-0 text-foreground backdrop-blur-[--spacing(1.75)] hover:bg-secondary app-mobile:min-h-10'
export const profileCoverActionWrapClass = 'contents text-[length:var(--text-xs)] font-semibold'

export const profilePresenceClass = 'profile-presence absolute right-[5%] bottom-[5%] z-4 box-border size-[clamp(14px,18%,29px)] rounded-full border-[length:clamp(2px,.28vw,4px)] border-solid border-card bg-success'
