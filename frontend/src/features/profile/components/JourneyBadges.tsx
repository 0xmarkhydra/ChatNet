import { useState } from 'react'
import { CheckCircle2, LockKeyhole, ArrowUpRight } from 'lucide-react'
import { useUiTranslation, formatUiNumber, useUiLocale } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { badgeStyles } from './ProfileTravelCollection'
import JourneyBadgeArt from './JourneyBadgeArt'
import { travelBadgeProgress } from '../utils/travelBadgeProgress'
import type { TravelPassport } from '../api/travelPassport'

export default function JourneyBadges({ data, open }: { data: TravelPassport; open?: () => void }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [filter, setFilter] = useState(0)
  const [selected, setSelected] = useState<string | null>(null)
  const all = Array.from(badgeStyles)
  const earned = new Set(data.badges ?? [])
  const count = all.filter(([code]) => earned.has(code)).length
  const number = (n: number) => formatUiNumber(n, locale)
  const options = ['profile.travelFilterAll', 'profile.travelUnlocked', 'profile.travelLocked'] as const
  const items = all.filter(([code]) => !filter || earned.has(code) === (filter === 1))
  const featured = all.find(([code]) => earned.has(code)) ?? all[0]
  const detail = selected ? badgeStyles.get(selected) : undefined
  const progress = selected ? travelBadgeProgress(selected, data) : null
  if (data.badges == null) return <p className="rounded-ui-lg bg-card p-4 text-ui-label text-muted-foreground">{t('profile.badgesUnavailable')}</p>
  const meter = <progress aria-label={t('profile.travelBadges')} value={count} max={all.length} className="h-2.5 w-full max-w-64 overflow-hidden rounded-full accent-primary"/>
  if (open) return (
    <button type="button" onClick={open} className="grid cursor-pointer gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4 text-start text-foreground hover:border-primary/50">
      <div className="flex items-center justify-between gap-2"><strong>{t('profile.travelBadges')}</strong><ArrowUpRight size={18} className="text-primary"/></div>
      <div className="flex items-center gap-3"><JourneyBadgeArt Icon={featured[1].Icon} earned={earned.has(featured[0])} className="w-16"/><div className="grid min-w-0 flex-1 gap-2"><strong>{number(count)} / {number(all.length)}</strong>{meter}<small>{t(featured[1].label)}</small></div></div>
    </button>
  )
  return <section className="grid min-w-0 gap-4">
    <div className="relative isolate flex min-h-40 items-center justify-between gap-4 overflow-hidden rounded-ui-xl bg-linear-to-br from-card via-sky-100 to-blue-200 p-5 dark:via-sky-950 dark:to-blue-950 sm:p-7">
      <div className="grid min-w-0 gap-3"><h2 className="m-0 text-ui-display font-bold">{t('profile.travelBadges')}</h2><div className="flex flex-wrap items-baseline gap-2"><strong className="text-4xl font-extrabold tabular-nums">{number(count)}/{number(all.length)}</strong><span>{t('profile.travelUnlocked')}</span></div>{meter}</div>
      <JourneyBadgeArt Icon={featured[1].Icon} earned={earned.has(featured[0])} className="w-24 sm:w-40"/>
    </div>
    <div className="flex flex-wrap gap-2">{options.map((key,i)=><Button key={key} variant={filter===i?'default':'outline'} aria-pressed={filter===i} onClick={()=>setFilter(i)}>{t(key)}</Button>)}</div>
    <div className="grid grid-cols-2 gap-3 @min-[600px]:grid-cols-3 @min-[850px]:grid-cols-4">
      {items.map(([code,{Icon,label}])=>{
        const done=earned.has(code), step=travelBadgeProgress(code,data)
        return <button type="button" key={code} onClick={()=>setSelected(code)} className="relative grid min-w-0 cursor-pointer justify-items-center gap-2 rounded-ui-xl border border-solid border-border-subtle bg-card p-4 text-center text-foreground shadow-ui-sm hover:border-primary/40">
          <span className="absolute end-3 top-3" aria-label={t(options[done?1:2])}>{done?<CheckCircle2 size={19} className="text-success"/>:<LockKeyhole size={17} className="text-muted-foreground"/>}</span>
          <JourneyBadgeArt Icon={Icon} earned={done} className="w-full max-w-32"/>
          <strong className="text-ui-body wrap-anywhere">{t(label)}</strong>
          {!done && step && <span className="flex w-full items-center gap-2"><progress aria-label={t(label)} value={step.current} max={step.total} className="h-2 min-w-0 flex-1 accent-primary"/><small className="tabular-nums">{number(step.current)}/{number(step.total)}</small></span>}
        </button>
      })}
      {!items.length && <p className="col-span-full text-center text-muted-foreground">{t('profile.travelNoResults')}</p>}
    </div>
    <Dialog open={Boolean(detail)} onOpenChange={v=>{if(!v)setSelected(null)}}>
      {detail && selected && <DialogContent><DialogTitle>{t(detail.label)}</DialogTitle><div className="grid justify-items-center gap-4"><JourneyBadgeArt Icon={detail.Icon} earned={earned.has(selected)} className="w-44"/><strong>{t(options[earned.has(selected)?1:2])}</strong>{progress&&<><progress aria-label={t(detail.label)} value={progress.current} max={progress.total} className="h-2 w-full accent-primary"/><span>{number(progress.current)} / {number(progress.total)}</span></>}</div></DialogContent>}
    </Dialog>
  </section>
}
