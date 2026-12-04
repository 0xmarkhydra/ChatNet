import { ChevronRight, LocateFixed, MapPin } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../types'
import { postLocationTags } from '../utils/publicPostLocation'

export default function PostLocationTag({ post, className = '' }: { post: Post; className?: string }) {
  const t = useUiTranslation()
  const tags = postLocationTags(post)
  if (!tags.length) return null
  return (
    <div className={`flex w-full min-w-0 flex-col gap-1 ${className}`}>
      {tags.map(tag => {
        const label = tag.label || t('feed.approximateLocation')
        const source = t(tag.usesGps ? 'feed.deviceLocation' : 'feed.selectedCheckIn')
        return (
          <a key={tag.usesGps ? 'gps' : 'checkin'} data-slot="post-location" data-source={tag.usesGps ? 'gps' : 'checkin'}
            className="flex w-full min-w-0 items-center gap-2.5 rounded-xl bg-muted/50 px-2.5 py-1.5 text-left no-underline transition-colors hover:bg-muted focus-visible:outline-2 focus-visible:outline-ring"
            title={source + ' · ' + label} aria-label={t('feed.openLocationMap') + ': ' + source + ' · ' + label}
            href={tag.href} target="_blank" rel="noopener noreferrer">
            <span className={`flex shrink-0 items-center justify-center ${tag.usesGps ? 'text-danger' : 'text-primary'}`}>
              {tag.usesGps ? <LocateFixed size={20} strokeWidth={2.4} aria-hidden="true" /> : <MapPin size={20} strokeWidth={2.4} aria-hidden="true" />}
            </span>
            <span className="flex min-w-0 flex-1 flex-col gap-0.5 [overflow-wrap:anywhere]">
              <span className="text-xs font-medium leading-snug text-foreground">{label}</span>
              <span className={`text-[10px] font-medium leading-tight ${tag.usesGps ? 'text-danger' : 'text-primary'}`}>{source}</span>
            </span>
            <ChevronRight size={14} className="ml-auto shrink-0 text-muted-foreground" aria-hidden="true" />
          </a>
        )
      })}
    </div>
  )
}