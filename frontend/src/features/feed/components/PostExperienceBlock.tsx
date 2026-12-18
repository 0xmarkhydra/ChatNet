import { useUiTranslation } from '@/shared/i18n/locale'
import type { PostExtras } from '../utils/postExtras'
import PostRatingChip from './PostRatingChip'

/**
 * Optional note box. Its rating chip sits above it; a note-less rating is shown
 * beside the check-in by PostLocationTag instead, so the block renders nothing then.
 */
export default function PostExperienceBlock({ extras, className = '' }: { extras: Pick<PostExtras, 'rating' | 'tip'>; className?: string }) {
  const t = useUiTranslation()
  const { rating, tip } = extras
  if (!tip) return null
  return (
    <div data-slot="post-experience" className={`flex min-w-0 flex-col items-start gap-2 text-sm text-foreground [overflow-wrap:anywhere] ${className}`}>
      {rating && <PostRatingChip rating={rating} />}
      <p className="m-0 w-full min-w-0 rounded-lg bg-warning/10 px-3 py-2"><strong className="mr-1.5 text-warning">{t('feed.experienceTipLabel')}</strong>{tip}</p>
    </div>
  )
}
