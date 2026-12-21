import { Star } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'

const tone = (value: number) => value >= 4 ? 'bg-success/10 text-success' : value >= 3 ? 'bg-warning/10 text-warning' : 'bg-danger/10 text-danger'

/** Star rating chip; colour follows the score so praise and complaints read differently at a glance. */
export default function PostRatingChip({ rating }: { rating: string }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const text = new Intl.NumberFormat(locale, { minimumFractionDigits: 1, maximumFractionDigits: 1 }).format(Number(rating))
  return (
    <span data-slot="post-rating" className={`inline-flex min-h-7 shrink-0 items-center gap-1 rounded-full px-2.5 text-xs font-semibold ${tone(Number(rating))}`}
      aria-label={t('feed.experienceRatingValue', { value: text })}>
      <Star size={14} fill="currentColor" aria-hidden="true" />{text}
    </span>
  )
}
