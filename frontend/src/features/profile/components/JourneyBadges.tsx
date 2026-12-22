import { useState, type ReactNode } from 'react'
import { CheckCircle2, LockKeyhole, ArrowUpRight } from 'lucide-react'
import { useUiTranslation, formatUiNumber, useUiLocale, type UiCopyKey } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { badgeStyles } from './ProfileTravelCollection'
import JourneyBadgeArt from './JourneyBadgeArt'
import TravelBadgeArt from './TravelBadgeArt'
import { travelBadgeProgress } from '../utils/travelBadgeProgress'
import { travelBadgeCodes, travelBadges, travelLevelNames, type TravelBadge, type TravelBadgeCode } from '../utils/travelBadgeLevels'
import type { TravelPassport } from '../api/travelPassport'

type Item = {
  code: string; label: UiCopyKey; done: boolean; status: UiCopyKey
  step: { current: number; total: number } | null; art: (className: string) => ReactNode
  leveled?: { code: TravelBadgeCode; badge?: TravelBadge }
}

export default function JourneyBadges({ data, open }: { data: TravelPassport; open?: () => void }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [filter, setFilter] = useState(0)
  const [selected, setSelected] = useState<string | null>(null)
  const earned = new Set(data.badges ?? [])
  const levels = new Map(travelBadges(data).map((badge) => [badge.code, badge]))
  const leveled = data.badgeLevels ? travelBadgeCodes.map((code): Item => {
    const badge = levels.get(code), level = badge?.level ?? 0, goal = badge?.goals[level]
    return {
      code, label: `profile.badge_${code}`, done: level > 0, status: level ? travelLevelNames[level - 1] : 'profile.travelLocked',
      step: badge && goal ? { current: badge.value, total: goal } : null,
      art: (className) => <TravelBadgeArt code={code} level={level} className={className}/>, leveled: { code, badge },
    }
  }) : []
  const all: Item[] = [...leveled, ...Array.from(badgeStyles, ([code, { Icon, label }]): Item => {
    const done = earned.has(code)
    return {
      code, label, done, status: done ? 'profile.travelUnlocked' : 'profile.travelLocked', step: done ? null : travelBadgeProgress(code, data),
      art: (className) => <JourneyBadgeArt Icon={Icon} earned={done} className={className}/>,
    }
  })]
  const count = all.filter((item) => item.done).length
  const number = (n: number) => formatUiNumber(n, locale)
  const options = ['profile.travelFilterAll', 'profile.travelUnlocked', 'profile.travelLocked'] as const
  const items = all.filter((item) => !filter || item.done === (filter === 1))
  const featured = all.find((item) => item.done) ?? all[0]
  const detail = all.find((item) => item.code === selected)
  if (data.badges == null) return <><h2 className="m-0 text-ui-section font-bold">{t('profile.travelBadges')}</h2><p className="rounded-ui-lg bg-card p-4 text-ui-label text-muted-foreground">{t('profile.badgesUnavailable')}</p></>
  const meter = <progress aria-label={t('profile.travelBadges')} value={count} max={all.length} className="h-2.5 w-full max-w-64 overflow-hidden rounded-full accent-primary"/>
  if (open) return (
    <button type="button" onClick={open} className="grid cursor-pointer gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4 text-start text-foreground hover:border-primary/50">
      <div className="flex items-center justify-between gap-2"><strong>{t('profile.travelBadges')}</strong><ArrowUpRight size={18} className="text-primary"/></div>
      <div className="flex items-center gap-3">{featured.art('w-16')}<div className="grid min-w-0 flex-1 gap-2"><strong>{number(count)} / {number(all.length)}</strong>{meter}<small>{t(featured.label)}</small></div></div>
    </button>
  )
  return <section className="grid min-w-0 gap-4">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelBadges')}</h2>
      <div className="grid gap-1.5 text-ui-label text-muted-foreground">
        <span><strong className="text-ui-section tabular-nums text-foreground">{number(count)} / {number(all.length)}</strong> {t('profile.travelUnlocked')}</span>
        {meter}
      </div>
    </header>
    <div className="flex flex-wrap gap-2">{options.map((key,i)=><Button key={key} className={filter===i?'rounded-full text-primary':'rounded-full'} variant={filter===i?'secondary':'outline'} aria-pressed={filter===i} onClick={()=>setFilter(i)}>{t(key)}</Button>)}</div>
    <div className="grid grid-cols-2 gap-3.5 @min-[600px]:grid-cols-3 @min-[850px]:grid-cols-4">
      {items.map(({ code, label, done, status, step, art }) =>
        <button type="button" key={code} onClick={()=>setSelected(code)} className="relative grid min-w-0 grid-cols-1 cursor-pointer content-start justify-items-center gap-3.5 rounded-ui-xl border border-solid border-border-subtle bg-linear-to-br from-accent/60 via-card to-card p-4.5 text-center text-foreground shadow-ui-sm hover:border-primary/40">
          <span className="absolute end-3 top-3" aria-label={t(options[done?1:2])}>{done?<CheckCircle2 size={19} className="text-success"/>:<LockKeyhole size={17} className="text-muted-foreground"/>}</span>
          {art('mt-2 w-full max-w-32')}
          <strong className="text-ui-body wrap-anywhere">{t(label)}</strong>
          {done && <span className="rounded-full bg-success/10 px-3 py-1 text-ui-caption font-semibold text-success">{t(status)}</span>}
          {!done && !step && <span className="text-ui-caption text-muted-foreground">{t(status)}</span>}
          {step && <span className="flex w-full min-w-0 items-center gap-2"><progress aria-label={t(label)} value={step.current} max={step.total} className="h-2 w-0 min-w-0 flex-1 accent-primary"/><small className="tabular-nums">{number(step.current)}/{number(step.total)}</small></span>}
        </button>)}
      {!items.length && <p className="col-span-full text-center text-muted-foreground">{t('profile.travelNoResults')}</p>}
    </div>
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
