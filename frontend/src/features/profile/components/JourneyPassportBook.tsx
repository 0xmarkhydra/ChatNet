import { useState } from 'react'
import { BookOpen, Globe2, MapPin, Plus, Stamp } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import UserAvatar from '@/shared/ui/UserAvatar'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { journeyEvents } from './JourneyHighlights'

export default function JourneyPassportBook({ passport, username, onCheckIn, onPlaces }: {
  passport: TravelPassportState
  username: string
  onCheckIn: () => void
  onPlaces: () => void
}) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selected, setSelected] = useState<string | null>(null)
  const data = passport.data
  const events = journeyEvents(passport, locale)
  const domestic = events.filter(v => !v.world)
  const international = events.filter(v => v.world)
  const active = events.find(v => (v.world ? 'world:' : 'vn:') + v.code === selected)
  const number = (n: number | null | undefined) => n == null ? '—' : formatUiNumber(n, locale)
  const date = (value: string) => Number.isFinite(Date.parse(value)) ? formatUiDate(value, locale, { dateStyle: 'medium', timeZone: 'UTC' }) : ''
  return <section className="grid min-w-0 gap-3">
    <div className="grid min-w-0 overflow-hidden rounded-ui-xl border-4 border-solid border-slate-700 bg-slate-800 p-1.5 shadow-ui-md sm:p-2.5">
      <div className="grid min-w-0 gap-px overflow-hidden rounded-ui-md bg-amber-900/25 @passport-spread:grid-cols-2">
        <div className="relative isolate grid min-w-0 content-start gap-5 bg-passport-paper p-5 text-slate-800 sm:p-7 dark:bg-slate-900 dark:text-slate-100">
          <div className="pointer-events-none absolute inset-0 -z-10 opacity-[.08] bg-[repeating-linear-gradient(135deg,transparent_0px,transparent_10px,currentColor_11px,transparent_12px)]"/>
          <div className="flex items-center gap-2 border-0 border-b border-solid border-current/15 pb-3"><BookOpen size={22}/><h2 className="m-0 text-ui-section font-bold">{t('profile.travelCard')}</h2></div>
          <div className="flex min-w-0 items-center gap-4"><UserAvatar name={username} username={username} size="xl" storyStatus="none"/><div className="min-w-0"><strong className="block truncate text-ui-display">{username}</strong><span className="block truncate text-ui-label opacity-70">@{username}</span></div></div>
          <div className="grid grid-cols-2 gap-3">
            <div className="rounded-ui-md border border-solid border-current/15 p-3"><MapPin size={18}/><strong className="block text-2xl font-bold tabular-nums">{number(data?.provincesVisited)} / {number(data?.provincesTotal)}</strong><span className="text-ui-caption">{t('profile.visitedProvinces')}</span></div>
            <div className="rounded-ui-md border border-solid border-current/15 p-3"><Globe2 size={18}/><strong className="block text-2xl font-bold tabular-nums">{number(data?.countriesCount)}</strong><span className="text-ui-caption">{t('profile.visitedCountries')}</span></div>
          </div>
          <div className="text-ui-label opacity-70">{t('profile.passportVisibility')}: {t(data?.visibility==='details'?'profile.passportDetails':data?.visibility==='counts'?'profile.passportCounts':'profile.passportPrivate')}</div>
          <Button variant="outline" onClick={onPlaces}><Globe2/>{t('profile.footprint')}</Button>
        </div>
        <div className="relative isolate grid min-w-0 content-start gap-4 bg-passport-page p-5 text-slate-800 sm:p-7 dark:bg-slate-900 dark:text-slate-100">
          <div className="pointer-events-none absolute inset-0 -z-10 bg-[radial-gradient(circle_at_center,transparent_45%,rgba(146,94,30,.08)_100%)]"/>
          {([{ key:'profile.travelMapVietnam', visits:domestic },{ key:'profile.travelMapWorld',visits:international }] as const).map(({key,visits})=><div key={key} className="grid min-w-0 gap-3">
            <h3 className="m-0 flex items-center gap-2 border-0 border-b border-solid border-current/15 pb-2 text-ui-section font-bold"><Stamp size={19}/>{t(key)}</h3>
            <div className="grid grid-cols-2 gap-3 @passport-stamps-trio:grid-cols-3">
              {visits.map(v=><button type="button" key={v.code} onClick={()=>setSelected((v.world?'world:':'vn:')+v.code)} className="grid min-w-0 -rotate-2 cursor-pointer justify-items-center gap-1 rounded-ui-sm border-2 border-dashed border-current bg-transparent p-2 text-center text-teal-700 dark:text-teal-300 hover:rotate-0 motion-reduce:transform-none">
                {v.world?<Globe2 size={24}/>:<MapPin size={24}/>}<strong className="text-ui-label wrap-anywhere">{v.label}</strong><time dateTime={v.firstVisitedAt} className="text-ui-caption">{date(v.firstVisitedAt)}</time>
              </button>)}
              {data?.geographyStatus==='ready'&&<button type="button" onClick={onCheckIn} aria-label={t('profile.travelCheckIn')} className="grid min-h-24 cursor-pointer place-items-center gap-1 rounded-ui-sm border-2 border-dashed border-current/25 bg-transparent p-2 text-current/60"><Plus size={24}/><span className="text-ui-caption">{t('profile.travelCheckIn')}</span></button>}
            </div>
          </div>)}
          {data?.geographyStatus!=='ready'&&<p className="m-0 text-ui-caption">{t(data?.geographyStatus==='partial'?'profile.travelPartial':'profile.travelUnavailable')}</p>}
        </div>
      </div>
    </div>
    <Dialog open={Boolean(active)} onOpenChange={open=>{if(!open)setSelected(null)}}>
      {active&&<DialogContent><DialogTitle>{active.label}</DialogTitle><p>{t('profile.travelFirstRecorded',{date:date(active.firstVisitedAt)})}</p><Button onClick={()=>{setSelected(null);onPlaces()}}><MapPin/>{t('profile.travelPlaces')}</Button></DialogContent>}
    </Dialog>
  </section>
}
