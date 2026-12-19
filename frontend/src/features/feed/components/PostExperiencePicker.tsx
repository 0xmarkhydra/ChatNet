import { useUiTranslation } from '@/shared/i18n/locale'
import { Compass, MapPin, Star, X } from 'lucide-react'
import { EXPERIENCE_TIP_LIMIT } from '../utils/postExtras'

const RATING_VALUES = ['1', '1.5', '2', '2.5', '3', '3.5', '4', '4.5', '5']
const fieldClass = 'w-full min-w-0 rounded-lg border border-border bg-card px-3 py-2 text-sm text-foreground outline-none placeholder:text-muted-foreground focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50'

export default function PostExperiencePicker({ rating, tip, hasLocation = true, placeRequired = false, onAddPlace, disabled, onRating, onTip, onClear }: {
  rating: string
  tip: string
  hasLocation?: boolean
  placeRequired?: boolean
  onAddPlace?: () => void
  disabled: boolean
  onRating: (rating: string) => void
  onTip: (tip: string) => void
  onClear: () => void
}) {
  const trUi = useUiTranslation()
  return (
    <section className="flex min-w-0 flex-col gap-3 rounded-lg bg-muted p-3" aria-label={trUi('feed.experience')}>
      <header className="flex items-center justify-between gap-2">
        <strong className="inline-flex items-center gap-1.5 text-sm text-foreground"><Compass size={17} aria-hidden="true" />{trUi('feed.experience')}</strong>
        <button type="button" className="grid size-8 place-items-center rounded-lg border-0 bg-transparent text-muted-foreground hover:bg-secondary hover:text-foreground disabled:opacity-50" disabled={disabled} aria-label={trUi('feed.experienceClear')} onClick={onClear}><X size={17} aria-hidden="true" /></button>
      </header>
      <div role="group" aria-label={trUi('feed.experienceRating')} className="flex flex-wrap gap-1">
        {RATING_VALUES.map(value => (
          <button key={value} type="button" disabled={disabled} aria-pressed={rating === value}
            aria-label={trUi('feed.experienceRatingValue', { value })}
            className="inline-flex h-8 min-w-11 items-center justify-center gap-1 rounded-lg border-0 bg-card px-2 text-xs text-foreground hover:bg-secondary aria-pressed:bg-secondary aria-pressed:text-primary disabled:opacity-50"
            onClick={() => onRating(rating === value ? '' : value)}>
            <Star size={13} aria-hidden="true" />{value}
          </button>
        ))}
      </div>
      <label className="flex min-w-0 flex-col gap-1 text-xs font-medium text-muted-foreground">
        {trUi('feed.experienceTip')}
        <textarea className={fieldClass + ' resize-none'} rows={2} value={tip} maxLength={EXPERIENCE_TIP_LIMIT} disabled={disabled}
          placeholder={trUi('feed.experienceTipPlaceholder')} onChange={event => onTip(event.target.value)} />
      </label>
      {!hasLocation && (
        <div className="flex min-w-0 flex-col items-start gap-2">
          <p className="m-0 text-xs text-muted-foreground">{trUi(placeRequired ? 'feed.experiencePlaceRequired' : 'feed.experiencePlaceHint')}</p>
          {onAddPlace && (
            <button type="button" disabled={disabled} onClick={onAddPlace}
              className="inline-flex h-8 items-center gap-1.5 rounded-lg border-0 bg-card px-3 text-xs font-medium text-primary hover:bg-secondary disabled:opacity-50">
              <MapPin size={14} aria-hidden="true" />{trUi('common.ui.checkIn')}
            </button>
          )}
        </div>
      )}
    </section>
  )
}
