import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { useMemo } from 'react'
import { ArrowRight, MapPin } from 'lucide-react'
import UserAvatar from '../../../shared/ui/UserAvatar'
import { userLabel } from '../../../shared/utils/userLabel'
import type { Post } from '../types'
import { feedSpotlight, spotlightExcerpt, type SpotlightItem } from '../utils/feedSpotlight'

type Props = {
  posts: Post[]
  onOpen: (post: Post) => void
}

/** Desktop "magazine" spotlight above the feed: a cover story with a photo and three more reads. */
export default function FeedSpotlight({ posts, onOpen }: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const spotlight = useMemo(() => feedSpotlight(posts), [posts])
  if (!spotlight) return null
  const { cover, reads } = spotlight
  const today = new Intl.DateTimeFormat(locale, { weekday: 'long', day: 'numeric', month: 'long' }).format(new Date())
  const excerpt = spotlightExcerpt(cover)
  const byline = (item: SpotlightItem) => userLabel(item.post.authorDisplayName, item.post.author)

  return (
    <section aria-label={trUi('feed.spotlightLabel')}
      className="hidden overflow-hidden rounded-2xl border border-solid border-border-subtle bg-card text-foreground app-desktop:block">
      <header className="flex items-baseline justify-between gap-3 border-0 border-b border-solid border-border-subtle px-5 pt-4 pb-3">
        <h2 className="m-0 text-ui-section font-extrabold tracking-[-.02em]">{trUi('feed.spotlight')}</h2>
        <span className="text-ui-caption text-muted-foreground first-letter:uppercase">{today}</span>
      </header>

      <button type="button" onClick={() => onOpen(cover.post)}
        className="group grid w-full cursor-pointer grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)] gap-0 border-0 bg-transparent p-0 text-left text-inherit focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-primary">
        <span className="relative block aspect-[4/3] overflow-hidden bg-(--sovo-surface2)">
          <img src={cover.image} alt="" loading="lazy" decoding="async"
            className="size-full object-cover motion-safe:transition-transform motion-safe:duration-500 group-hover:scale-[1.03]" />
        </span>
        <span className="flex min-w-0 flex-col gap-2.5 p-5">
          {cover.kicker && <span className="flex items-center gap-1 text-ui-caption font-bold uppercase tracking-[.08em] text-primary">
            <MapPin size={13} aria-hidden="true" />{cover.kicker}</span>}
          <strong className="text-[1.5rem] leading-[1.2] font-extrabold tracking-[-.02em] text-foreground group-hover:text-primary">{cover.headline}</strong>
          {excerpt && <span className="line-clamp-3 text-ui-body leading-[1.55] text-muted-foreground">{excerpt}</span>}
          <span className="mt-auto flex items-center gap-2 pt-1 text-ui-caption text-muted-foreground">
            <UserAvatar username={cover.post.author} name={byline(cover)} size="sm" />
            <span className="min-w-0 flex-1 truncate font-semibold text-foreground">{byline(cover)}</span>
            <span className="flex items-center gap-1 font-semibold text-primary">{trUi('feed.spotlightRead')}<ArrowRight size={14} aria-hidden="true" /></span>
          </span>
        </span>
      </button>

      <ol aria-label={trUi('feed.spotlightMore')}
        className="m-0 grid list-none grid-cols-3 gap-0 border-0 border-t border-solid border-border-subtle p-0">
        {reads.map((read, index) => (
          <li key={read.post.id} className={index > 0 ? 'border-0 border-l border-solid border-border-subtle' : undefined}>
            <button type="button" onClick={() => onOpen(read.post)}
              className="group flex h-full w-full cursor-pointer flex-col gap-2 border-0 bg-transparent p-4 text-left text-inherit hover:bg-(--sovo-surface-tint) focus-visible:outline-2 focus-visible:outline-offset-[-2px] focus-visible:outline-primary">
              {read.image
                ? <img src={read.image} alt="" loading="lazy" decoding="async" className="aspect-[16/10] w-full rounded-ui-md object-cover" />
                : <span className="text-[2rem] leading-none font-extrabold text-primary/35" aria-hidden="true">{String(index + 2).padStart(2, '0')}</span>}
              {read.kicker && <span className="truncate text-ui-fine font-bold uppercase tracking-[.08em] text-primary">{read.kicker}</span>}
              <strong className="line-clamp-3 text-ui-body leading-[1.35] font-bold text-foreground group-hover:text-primary">{read.headline}</strong>
              <span className="mt-auto truncate text-ui-caption text-muted-foreground">{byline(read)}</span>
            </button>
          </li>
        ))}
      </ol>
    </section>
  )
}
