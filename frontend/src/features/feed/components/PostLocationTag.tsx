import { Link, useInRouterContext } from 'react-router-dom'
import { placeUrl } from '@/shared/api/places'
import { MapPin } from 'lucide-react'
import { cn } from '@/shared/lib/utils'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../types'
import PostRatingChip from './PostRatingChip'
import { parsePostExtras } from '../utils/postExtras'
import { postLocationTags } from '../utils/publicPostLocation'

export default function PostLocationTag({ post, className = '' }: { post: Post; className?: string }) {
  const t = useUiTranslation()
  const routed = useInRouterContext()
  const extras = parsePostExtras(post.content ?? '')
  const rating = extras.tip ? '' : extras.rating
  const place = post.visibility === 'public' && !post.communityId ? post.place : undefined
  const tags = postLocationTags(post).filter(tag => !place || tag.usesGps)
  const chip = place && <span className="inline-flex min-h-7 items-center gap-1 rounded-full bg-secondary px-2 text-xs font-medium text-primary hover:underline"><MapPin size={14} aria-hidden="true" />{place.name}</span>
  if (!rating && !place && !tags.length) return null
  return (
    <div className={cn("flex w-full min-w-0 flex-wrap items-center gap-1.5", className)}>
      {rating && <PostRatingChip rating={rating} />}
      {place && (routed
        ? <Link to={placeUrl(place.id)} onClick={event => event.stopPropagation()}>{chip}</Link>
        : <a href={placeUrl(place.id)}>{chip}</a>)}
      {tags.map(tag => {
        const label = tag.label || t('feed.approximateLocation')
        const source = t(tag.usesGps ? 'feed.deviceLocation' : 'feed.selectedCheckIn')
        return (
          <a key={tag.usesGps ? 'gps' : 'checkin'} data-slot="post-location" data-source={tag.usesGps ? 'gps' : 'checkin'}
            className={cn("inline-flex min-w-0 max-w-full items-center gap-1 whitespace-nowrap rounded-full border-0 px-2 py-0.5 text-xs font-medium leading-5 no-underline focus-visible:outline-2 focus-visible:outline-ring",
              tag.usesGps ? "bg-primary/10 text-primary hover:bg-primary/15" : "bg-muted text-foreground hover:bg-muted/80")}
            title={source + ' · ' + label} aria-label={t('feed.openLocationMap') + ': ' + source + ' · ' + label}
            href={tag.href} target="_blank" rel="noopener noreferrer">
            {tag.usesGps ? <MapPin size={14} className="shrink-0" aria-hidden="true" /> : <span className="shrink-0">{t('feed.checkInShort')} ·</span>}
            <span data-slot="location-name" className="min-w-0 truncate">{label}</span>
          </a>
        )
      })}
    </div>
  )
}