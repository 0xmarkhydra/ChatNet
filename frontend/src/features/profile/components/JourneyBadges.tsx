import { useState } from 'react'
import { Check, LockKeyhole } from 'lucide-react'
import { useUiTranslation, formatUiNumber, useUiLocale } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { badgeStyles } from './ProfileTravelCollection'
import { cn } from '@/shared/lib/utils'

export default function JourneyBadges({ earned, open }: { earned: string[]; open?: () => void }) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [filter, setFilter] = useState(0)
  const all = Array.from(badgeStyles)
  const count = all.filter(([code]) => earned.includes(code)).length
  const options = ['profile.travelFilterAll', 'profile.travelUnlocked', 'profile.travelLocked'] as const
  const items = all.filter(([code]) => !filter || earned.includes(code) === (filter === 1))
  const summary = (
    <div className="flex items-center justify-between gap-2 text-ui-label">
      <strong>{t('profile.travelBadges')}</strong>
      <span className="text-primary">
        {formatUiNumber(count, locale)} / {formatUiNumber(all.length, locale)}
      </span>
    </div>
  )
  const seals = items.map(([code, { Icon, surface, label, icon }]) => {
    const done = earned.includes(code)
    return (
      <div
        key={code}
        title={t(label)}
        className={cn(
          'group grid justify-items-center gap-2 text-center',
          !open && 'rounded-ui-xl border border-solid border-border-subtle bg-card p-4 shadow-ui-sm',
          !open && done && surface,
        )}
      >
        <span
          className={cn(
            'relative grid aspect-square place-items-center rounded-full motion-safe:transition-transform group-hover:-rotate-6',
            open ? 'w-full max-w-14' : 'w-24',
            done ? icon : 'bg-muted text-muted-foreground',
          )}
        >
          <svg
            viewBox="0 0 100 100"
            className="absolute inset-0 size-full"
            fill="none"
            stroke="currentColor"
            aria-hidden="true"
          >
            <circle cx="50" cy="50" r="46" strokeWidth="2" />
            <circle cx="50" cy="50" r="40" strokeDasharray="1 4" strokeWidth="3" />
            <path d="M23 59Q50 95 77 59M23 41Q50 5 77 41" strokeWidth="2" />
            <path d="M45 23l5-6 5 6-5 6zM45 77l5-6 5 6-5 6z" fill="currentColor" />
          </svg>
          <Icon className="size-2/5" strokeWidth={1.7} />
        </span>
        {!open && (
          <>
            <strong className="text-ui-body">{t(label)}</strong>
            <span className="flex items-center gap-1 text-ui-caption text-muted-foreground">
              {done ? <Check size={15} /> : <LockKeyhole size={14} />}
              {t(options[done ? 1 : 2])}
            </span>
          </>
        )}
      </div>
    )
  })
  const focus = Math.max(
    0,
    all.reduce((last, [code], i) => (earned.includes(code) ? i : last), 0),
  )
  if (open)
    return (
      <button
        type="button"
        onClick={open}
        className="grid cursor-pointer gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4 text-foreground hover:border-primary/50"
      >
        {summary}
        <div className="flex items-center gap-3 text-start">
          <div className="w-14 shrink-0">{seals[focus]}</div>
          <div className="grid flex-1 gap-1">
            <strong className="text-ui-label">{t(all[focus][1].label)}</strong>
            <span className="text-ui-caption text-muted-foreground">
              {t(count ? 'profile.travelUnlocked' : 'profile.travelLocked')}
            </span>
            <div className="mt-1 flex gap-1">
              {all.map(([key], i) => (
                <span key={key} className={cn('h-1 flex-1 rounded-full', i < count ? 'bg-primary' : 'bg-muted')} />
              ))}
            </div>
          </div>
        </div>
      </button>
    )
  return (
    <div className="grid gap-4">
      <div className="grid gap-3 rounded-ui-lg bg-card p-4">
        {summary}
        <div className="flex gap-1">
          {all.map(([code]) => (
            <span
              key={code}
              className={cn('h-1.5 flex-1 rounded-full', earned.includes(code) ? 'bg-success' : 'bg-muted')}
            />
          ))}
        </div>
      </div>
      <div className="flex flex-wrap gap-1">
        {options.map((key, i) => (
          <Button
            key={key}
            variant={filter === i ? 'default' : 'ghost'}
            aria-pressed={filter === i}
            onClick={() => setFilter(i)}
          >
            {t(key)}
          </Button>
        ))}
      </div>
      <div className="grid grid-cols-2 gap-3 @badges-trio:grid-cols-3 @journey-desktop:grid-cols-5">
        {seals.length ? seals : <p>{t('profile.travelNoResults')}</p>}
      </div>
    </div>
  )
}
