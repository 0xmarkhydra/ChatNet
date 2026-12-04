import { ChevronRight, LocateFixed, MapPin } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../types'
import { postLocationTags } from '../utils/publicPostLocation'

export default function PostLocationTag({ post }: { post: Post }) {
  const t = useUiTranslation()
  const tags = postLocationTags(post)
  if (!tags.length) return null
  return (
    <div className="flex min-w-0 flex-col gap-1">
      {tags.map(tag => {
        const label = tag.label || t('feed.approximateLocation')
        const [locality, ...area] = label.split(',').map(part => part.trim()).filter(Boolean)
        const source = t(tag.usesGps ? 'feed.deviceLocation' : 'feed.selectedCheckIn')
        return (
          <a key={tag.usesGps ? 'gps' : 'checkin'} data-slot="post-location" data-source={tag.usesGps ? 'gps' : 'checkin'}
            className="group flex w-fit min-w-0 max-w-full items-center gap-2 rounded-xl py-1 pr-1 text-left no-underline hover:bg-muted focus-visible:outline-2 focus-visible:outline-ring"
            title={source + ' · ' + label} aria-label={t('feed.openLocationMap') + ': ' + source + ' · ' + label}
            href={tag.href} target="_blank" rel="noopener noreferrer">
            <span className={`grid size-9 shrink-0 place-items-center rounded-lg ${tag.usesGps ? 'bg-danger/10 text-danger' : 'bg-primary/10 text-primary'}`}>
              {tag.usesGps ? <LocateFixed size={20} strokeWidth={2.4} aria-hidden="true" /> : <MapPin size={20} strokeWidth={2.4} aria-hidden="true" />}
            </span>
            <span className="flex min-w-0 flex-col gap-0.5 [overflow-wrap:anywhere]">
              <span className={`text-[10px] font-semibold leading-tight ${tag.usesGps ? 'text-danger' : 'text-primary'}`}>{source}</span>
              <span className="text-sm font-semibold leading-snug text-foreground">{locality || label}</span>
              {area.length > 0 && <span className="text-xs leading-snug text-muted-foreground">{area.join(', ')}</span>}
            </span>
            <ChevronRight size={14} className="shrink-0 text-muted-foreground" aria-hidden="true" />
          </a>
        )
      })}
    </div>
  )
}
