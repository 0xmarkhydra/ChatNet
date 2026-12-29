import { useState, type ReactNode } from 'react'
import { useUiTranslation, formatUiNumber, useUiLocale, type UiCopyKey } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { badgeStyles } from './ProfileTravelCollection'
import JourneyBadgeArt, { tierFills } from './JourneyBadgeArt'
import { cn } from '@/shared/lib/utils'
import TravelBadgeArt from './TravelBadgeArt'
import { travelBadgeProgress } from '../utils/travelBadgeProgress'
import { travelBadgeCodes, travelBadges, travelLevelNames, type TravelBadge, type TravelBadgeCode } from '../utils/travelBadgeLevels'
import type { TravelPassport } from '../api/travelPassport'

type Item = {
  code: string; label: UiCopyKey; done: boolean; status: UiCopyKey
  step: { current: number; total: number } | null; tiers: number; tier: number; art: (className: string) => ReactNode
  leveled?: { code: TravelBadgeCode; badge?: TravelBadge }
}

const categories = [
  { label: 'profile.placesExplore', codes: ['first_checkin', 'ten_provinces', 'all_vietnam', 'three_countries'] },
  { label: 'profile.travelTrips', codes: ['five_shared_trips'] },
] as const
const options = ['profile.travelFilterAll', 'profile.travelUnlocked', 'profile.travelLocked'] as const

export default function JourneyBadges({ data, onAction }: { data: TravelPassport; onAction: (code: string) => void }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [filter, setFilter] = useState(0)
  const [selected, setSelected] = useState<string | null>(null)
  const number = (n: number) => formatUiNumber(n, locale)
  const title = <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelBadges')}</h2>
  if (data.badges == null) return <>{title}<p className="rounded-ui-lg bg-card p-4 text-ui-label text-muted-foreground">{t('profile.badgesUnavailable')}</p></>
  const earned = new Set(data.badges)
  const levels = new Map(travelBadges(data).map((badge) => [badge.code, badge]))
  const leveled = data.badgeLevels ? travelBadgeCodes.map((code): Item => {
    const badge = levels.get(code), level = badge?.level ?? 0, goal = badge?.goals[level]
    return {
      code, label: `profile.badge_${code}`, done: level > 0, status: level ? travelLevelNames[level - 1] : 'profile.travelLocked',
      step: badge && goal ? { current: badge.value, total: goal } : null, tiers: badge?.goals.length ?? 5, tier: level,
      art: (className) => <TravelBadgeArt code={code} level={level} className={className}/>, leveled: { code, badge },
    }
  }) : []
  const originals = Array.from(badgeStyles, ([code, { Icon, label, shape, tint }]): Item => {
    const done = earned.has(code), step = done ? null : travelBadgeProgress(code, data)
    return {
      code, label, done, status: done ? 'profile.travelUnlocked' : 'profile.travelLocked', step, tiers: 1, tier: done ? 1 : 0,
      art: (className) => <JourneyBadgeArt Icon={Icon} shape={shape} tint={tint} code={code} earned={done} className={className}/>,
    }
  })
  const all = [...leveled, ...originals]
  const detail = all.find((item) => item.code === selected)
  const near = originals.flatMap(({ step, ...item }) => step && step.current > 0 ? [{ ...item, ...step }] : [])
    .sort((a, b) => b.current / b.total - a.current / a.total).slice(0, 3)
  const sections = [
    { label: null, items: leveled },
    ...categories.map(({ label, codes }) => ({ label, items: originals.filter((item) => (codes as readonly string[]).includes(item.code)) })),
  ].map((section) => ({ ...section, items: section.items.filter((item) => !filter || item.done === (filter === 1)) }))
    .filter((section) => section.items.length)
  return <section className="@container grid min-w-0 gap-4">
    <header className="flex flex-wrap items-center justify-between gap-3">
      {title}
      <span className="text-ui-label tabular-nums text-muted-foreground">{t('profile.dashBadgeUnlocked', { earned: number(all.filter((item) => item.done).length), total: number(all.length) })}</span>
    </header>
    <div className="flex flex-wrap gap-2">{options.map((key, i) => <Button key={key} className={filter === i ? 'rounded-full text-primary' : 'rounded-full'} variant={filter === i ? 'secondary' : 'outline'} aria-pressed={filter === i} onClick={() => setFilter(i)}>{t(key)}</Button>)}</div>
    {filter !== 1 && near.length > 0 && <section className="grid gap-3">
      <h3 className="m-0 text-ui-section font-bold">{t('profile.badgesAlmost')}</h3>
      <ul className="m-0 grid list-none gap-3 p-0 @xl:grid-cols-2 @3xl:grid-cols-3">
        {near.map(({ code, art, label, current, total }) => <li key={code} className="flex min-w-0 items-center gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-4">
          <button type="button" aria-label={t(label)} onClick={() => setSelected(code)} className="shrink-0 cursor-pointer border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-primary">
            {art('w-19')}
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
    {sections.map(({ label: heading, items }) => <section key={heading ?? 'levels'} className="grid gap-3">
      {heading && <h3 className="m-0 text-ui-section font-bold">{t(heading)}</h3>}
      <ul className="m-0 grid list-none grid-cols-3 gap-0.5 rounded-ui-xl border border-solid border-border-subtle bg-card p-2 @xl:grid-cols-4 @xl:gap-2 @xl:p-4 @3xl:grid-cols-6">
        {items.map(({ code, label, status, step, art, done, tier, tiers }) => <li key={code} className="grid min-w-0 odd:[&_[data-emblem]]:-rotate-3 even:[&_[data-emblem]]:rotate-3">
          <button type="button" onClick={() => setSelected(code)} className="grid min-w-0 cursor-pointer content-start justify-items-center gap-1.5 rounded-ui-lg border-0 bg-transparent px-1 py-2.5 text-center text-foreground hover:bg-muted focus-visible:outline-2 focus-visible:outline-primary">
            {art('w-20 @xl:w-23')}
            <strong className={cn('text-ui-label wrap-anywhere', !done && 'font-medium text-muted-foreground')}>{t(label)}</strong>
            <span aria-hidden="true" className="flex gap-1">{Array.from({ length: tiers }, (_, i) => <i key={i} className={cn('size-1.5 rounded-full', i < tier ? tierFills[tiers === 1 ? 2 : i] : 'bg-border')}/>)}</span>
            <span className={step ? 'sr-only' : 'text-ui-caption text-muted-foreground'}>{t(status)}</span>
            {step && <span className="text-ui-caption tabular-nums text-muted-foreground">{number(step.current)} / {number(step.total)}</span>}
          </button>
        </li>)}
      </ul>
    </section>)}
    {!sections.length && <p className="text-center text-muted-foreground">{t('profile.travelNoResults')}</p>}
    <Dialog open={Boolean(detail)} onOpenChange={v=>{if(!v)setSelected(null)}}>
      {detail && <DialogContent aria-describedby={undefined} className="max-h-[92dvh] overflow-y-auto"><DialogTitle>{t(detail.label)}</DialogTitle><div className="grid justify-items-center gap-4">
        {detail.art('w-44')}
        <strong>{t(detail.status)}</strong>
        {detail.step&&<><progress aria-label={t(detail.label)} value={detail.step.current} max={detail.step.total} className="h-2 w-full accent-primary"/><span className="tabular-nums">{number(detail.step.current)} / {number(detail.step.total)}</span></>}
        {detail.leveled?.badge?.level === 5 && <span className="text-ui-label text-success">{t('profile.badgeMaxLevel')}</span>}
        {detail.leveled && <LevelGuide {...detail.leveled}/>}
      </div></DialogContent>}
    </Dialog>
  </section>
}

function LevelGuide({ code, badge }: { code: TravelBadgeCode; badge?: TravelBadge }) {
  const t = useUiTranslation(), locale = useUiLocale()
  return <div className="grid w-full min-w-0 gap-3 text-ui-label">
    <div className="grid gap-1"><strong>{t('profile.badgeCondition')}</strong><p className="m-0 wrap-anywhere">{t(`profile.badgeRule_${code}`)}</p></div>
    {badge && <ol className="m-0 grid list-none grid-cols-5 gap-1 p-0">
      {badge.goals.map((goal, index) => <li key={goal} className="grid min-w-0 content-start justify-items-center gap-1 text-center text-ui-caption">
        <TravelBadgeArt code={code} level={index + 1} className={badge.level > index ? 'w-full max-w-16' : 'w-full max-w-16 opacity-45 grayscale'}/>
        <strong className="tabular-nums">{formatUiNumber(goal, locale)}</strong>
        <span className="wrap-anywhere text-muted-foreground">{t(travelLevelNames[index])}</span>
      </li>)}
    </ol>}
    <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.badgeEvidence')}</p>
  </div>
}
