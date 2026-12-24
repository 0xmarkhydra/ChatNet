import { useState } from 'react'
import { useUiTranslation, formatUiNumber, useUiLocale } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { badgeStyles } from './ProfileTravelCollection'
import JourneyBadgeArt from './JourneyBadgeArt'
import { travelBadgeProgress } from '../utils/travelBadgeProgress'
import type { TravelPassport } from '../api/travelPassport'

const categories = [
  { label: 'profile.placesExplore', codes: ['first_checkin', 'ten_provinces', 'all_vietnam', 'three_countries'] },
  { label: 'profile.travelTrips', codes: ['five_shared_trips'] },
] as const

export default function JourneyBadges({ data, onAction }: { data: TravelPassport; onAction: (code: string) => void }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selected, setSelected] = useState<string | null>(null)
  const all = Array.from(badgeStyles)
  const earned = new Set(data.badges ?? [])
  const count = all.filter(([code]) => earned.has(code)).length
  const number = (n: number) => formatUiNumber(n, locale)
  const detail = selected ? badgeStyles.get(selected) : undefined
  const progress = selected ? travelBadgeProgress(selected, data) : null
  const near = all.flatMap(([code, style]) => {
    const step = earned.has(code) ? null : travelBadgeProgress(code, data)
    return step && step.current > 0 ? [{ code, ...style, ...step }] : []
  }).sort((a, b) => b.current / b.total - a.current / a.total).slice(0, 3)
  const title = <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelBadges')}</h2>
  if (data.badges == null) return <>{title}<p className="rounded-ui-lg bg-card p-4 text-ui-label text-muted-foreground">{t('profile.badgesUnavailable')}</p></>
  return <section className="@container grid min-w-0 gap-4">
    <header className="flex flex-wrap items-center justify-between gap-3">
      {title}
      <span className="text-ui-label tabular-nums text-muted-foreground">{t('profile.dashBadgeUnlocked', { earned: number(count), total: number(all.length) })}</span>
    </header>
    {near.length > 0 && <section className="grid gap-3">
      <h3 className="m-0 text-ui-section font-bold">{t('profile.badgesAlmost')}</h3>
      <ul className="m-0 grid list-none gap-3 p-0 @xl:grid-cols-2 @3xl:grid-cols-3">
        {near.map(({ code, Icon, shape, tint, label, current, total }) => <li key={code} className="flex min-w-0 items-center gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-4">
          <button type="button" aria-label={t(label)} onClick={() => setSelected(code)} className="shrink-0 cursor-pointer border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-primary">
            <JourneyBadgeArt Icon={Icon} shape={shape} tint={tint} earned className="w-14" />
          </button>
          <div className="grid min-w-0 flex-1 justify-items-start gap-1.5">
            <strong className="text-ui-body wrap-anywhere">{t(label)}</strong>
            <small className="text-muted-foreground">{t('profile.dashBadgeLeft', { count: total - current })}</small>
            <progress aria-label={t(label)} value={current} max={total} className="h-2 w-full accent-primary" />
            <Button variant="outline" size="sm" onClick={() => onAction(code)}>{t('profile.badgeGo')}</Button>
          </div>
        </li>)}
      </ul>
    </section>}
    {categories.map(category => <section key={category.label} className="grid gap-3">
      <h3 className="m-0 text-ui-section font-bold">{t(category.label)}</h3>
      <ul className="m-0 grid list-none grid-cols-2 gap-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-5 @xl:grid-cols-4 @3xl:grid-cols-6">
        {category.codes.map(code => {
          const { Icon, label, shape, tint } = badgeStyles.get(code)!
          const done = earned.has(code), step = travelBadgeProgress(code, data)
          const started = done || !!step && step.current > 0
          return <li key={code} className="grid min-w-0">
            <button type="button" onClick={() => setSelected(code)} className="grid min-w-0 cursor-pointer content-start justify-items-center gap-2 rounded-ui-md border-0 bg-transparent p-1 text-center text-foreground hover:bg-muted focus-visible:outline-2 focus-visible:outline-primary">
              <JourneyBadgeArt Icon={Icon} shape={shape} tint={tint} earned={started} className="w-20" />
              <strong className="text-ui-label wrap-anywhere">{t(label)}</strong>
              <span className="text-ui-caption tabular-nums text-muted-foreground">
                {done ? t('profile.travelUnlocked') : step ? number(step.current) + ' / ' + number(step.total) : t('profile.travelLocked')}
              </span>
            </button>
          </li>
        })}
      </ul>
    </section>)}
    <Dialog open={Boolean(detail)} onOpenChange={v=>{if(!v)setSelected(null)}}>
      {detail && selected && <DialogContent aria-describedby={undefined}><DialogTitle>{t(detail.label)}</DialogTitle><div className="grid justify-items-center gap-4"><JourneyBadgeArt Icon={detail.Icon} shape={detail.shape} tint={detail.tint} earned={earned.has(selected) || !!progress && progress.current > 0} className="w-44"/><strong>{t(earned.has(selected)?'profile.travelUnlocked':'profile.travelLocked')}</strong>{progress&&<><progress aria-label={t(detail.label)} value={progress.current} max={progress.total} className="h-2 w-full accent-primary"/><span>{number(progress.current)} / {number(progress.total)}</span></>}</div></DialogContent>}
    </Dialog>
  </section>
}
