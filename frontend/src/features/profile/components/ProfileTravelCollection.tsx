import { Award, Compass, Globe, MapPin, Mountain, Route, CalendarDays, Luggage, ChevronRight } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import type { ReactNode } from 'react'
import type { TravelTrip } from '../api/travelPassport'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogTrigger, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import TravelCover from './TravelCover'
import { TravelPhotoOpener, type TravelMedia } from './TravelMediaViewer'
import JourneyBadgeArt, { type BadgeShape } from './JourneyBadgeArt'
import type { TravelPassportState } from '../hooks/useTravelPassport'

export const badgeStyles = new Map<string, { label: UiCopyKey; Icon: typeof Award; shape: BadgeShape; tint: string; surface: string; icon: string }>([
  ['first_checkin', { tint: 'text-blue-700', shape: 'circle', label: 'profile.badgeFirstCheckin', Icon: MapPin, surface: 'bg-accent', icon: 'bg-primary text-primary-foreground' }],
  ['ten_provinces', { tint: 'text-amber-700', shape: 'hexagon', label: 'profile.badgeTenProvinces', Icon: Compass, surface: 'bg-warning/10', icon: 'bg-warning/20 text-warning' }],
  ['all_vietnam', { tint: 'text-teal-700', shape: 'shield', label: 'profile.badgeAllVietnam', Icon: Mountain, surface: 'bg-success/10', icon: 'bg-success/20 text-success' }],
  ['three_countries', { tint: 'text-violet-700', shape: 'octagon', label: 'profile.badgeThreeCountries', Icon: Globe, surface: 'bg-info/10', icon: 'bg-info/20 text-info' }],
  ['five_shared_trips', { tint: 'text-pink-700', shape: 'ticket', label: 'profile.badgeFiveTrips', Icon: Route, surface: 'bg-accent', icon: 'bg-primary text-primary-foreground' }],
])

const tripGrid = 'grid grid-cols-1 @sm:grid-cols-2 gap-3'


export default function ProfileTravelCollection({ kind, passport, compact=false, action, tripsOverride, list=false, onTrip, photosFor }: { photosFor?:(destination:string,start:string,end:string)=>TravelMedia[]; kind: 'badges' | 'trips'; passport?: TravelPassportState; compact?:boolean; action?:ReactNode; tripsOverride?:TravelTrip[]; list?:boolean; onTrip?:(trip:TravelTrip)=>void }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const badges = kind === 'badges'
  const data = passport?.data
  const badgeItems = data?.badges?.flatMap(code => {
    const badge = badgeStyles.get(code)
    return badge ? [{ code, ...badge }] : []
  })
  const trips = tripsOverride ?? data?.trips
  const gridClass=list?'grid grid-cols-1 gap-4.5':compact?'grid grid-cols-1 @min-[350px]:grid-cols-2 @min-[530px]:grid-cols-3 gap-2.5':tripGrid
  const available = badges ? data?.badges != null : trips != null
  const formatDate = (day: string) => {
    const date = new Date(day + 'T00:00:00Z')
    return Number.isNaN(date.getTime()) ? day : formatUiDate(date, locale, { dateStyle: 'medium', timeZone: 'UTC' })
  }
  const compactRange=(start:string,end:string)=>{
    const a=new Date(start+'T00:00:00Z'), b=new Date(end+'T00:00:00Z')
    if(!Number.isFinite(a.getTime())||!Number.isFinite(b.getTime()))return formatDate(start)+' – '+formatDate(end)
    if(a.getUTCFullYear()===b.getUTCFullYear()&&a.getUTCMonth()===b.getUTCMonth()){
      const month=new Intl.DateTimeFormat(locale,{month:'short',year:'numeric',timeZone:'UTC'}).format(b)
      return a.getUTCDate()+'–'+b.getUTCDate()+' '+month
    }
    return formatDate(start)+' – '+formatDate(end)
  }
  const duration = (start: string, end: string) => {
    const days = (Date.parse(end + 'T00:00:00Z') - Date.parse(start + 'T00:00:00Z')) / 86400000 + 1
    return Number.isSafeInteger(days) && days > 0 ? formatUiNumber(days, locale, { style: 'unit', unit: 'day', unitDisplay: 'short' }) : null
  }

  if (badges && compact && badgeItems?.length) {
    const first = badgeItems[0]
    return <section className="min-w-0 rounded-ui-lg border border-solid border-border-subtle bg-card p-1.5 shadow-ui-sm">
      <Dialog>
        <DialogTrigger asChild>
          <button type="button" className="relative isolate flex w-full min-h-[68px] items-center gap-3 overflow-hidden rounded-ui-md border-0 bg-linear-to-r from-sky-50 to-blue-100 p-2.5 text-start text-foreground cursor-pointer hover:brightness-95 focus-visible:outline-2 focus-visible:outline-primary dark:from-sky-950 dark:to-blue-950">
            <JourneyBadgeArt Icon={first.Icon} tint={first.tint} earned className="w-12"/>
            <span className="grid min-w-0 flex-1 gap-1"><strong className="wrap-anywhere text-ui-body font-bold">{t('profile.travelBadges')}</strong><span className="wrap-anywhere text-ui-caption">{t(first.label)}</span></span>
            {badgeItems.length>1&&<span className="text-ui-caption text-muted-foreground">+{formatUiNumber(badgeItems.length-1,locale)}</span>}
            <ChevronRight size={17} className="shrink-0 text-primary"/>
          </button>
        </DialogTrigger>
        <DialogContent aria-describedby={undefined}>
          <DialogTitle>{t('profile.travelBadges')}</DialogTitle>
          <ul className="m-0 grid max-h-[65dvh] list-none gap-2 overflow-y-auto p-0">
            {badgeItems.map(({code,label,Icon,surface,tint})=><li key={code} className={`flex items-center gap-3 rounded-ui-md p-3 ${surface}`}><JourneyBadgeArt Icon={Icon} tint={tint} earned className="w-10"/><strong className="wrap-anywhere text-ui-label">{t(label)}</strong></li>)}
          </ul>
        </DialogContent>
      </Dialog>
    </section>
  }

  return <section className={list ? "@container grid min-w-0 gap-4" : badges ? 'grid min-w-0 gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-3.5 shadow-ui-sm' : '@container grid min-w-0 gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-3.5 shadow-ui-sm'}>
    {!list && <div className="flex items-center justify-between gap-2"><h2 className="m-0 flex items-center gap-2 text-ui-section font-bold leading-tight text-foreground">{badges?<Award size={21} className="text-info"/>:<Luggage size={21} className="text-success"/>}{t(badges ? 'profile.travelBadges' : list?'profile.travelTrips':'profile.featuredTrips')}</h2>{!badges&&trips&&!compact&&<span className="text-ui-caption text-muted-foreground">{formatUiNumber(trips.length,locale)}</span>}{action}</div>}
    {passport?.busy && !data ? <div role="status" aria-busy="true" aria-label={t('common.loading')} className={badges ? 'grid grid-cols-2 gap-ui-3' : tripGrid}>
      {Array.from({ length: badges ? 4 : 3 }, (_, index) => <div key={index} aria-hidden="true" className={badges ? "h-32 rounded-ui-lg bg-accent motion-safe:animate-pulse" : "overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card"}>{!badges && <><div className="aspect-[8/5] bg-accent motion-safe:animate-pulse" /><div className="grid gap-ui-2 p-ui-4"><div className="h-4 w-3/4 rounded bg-muted motion-safe:animate-pulse" /><div className="h-3 w-1/2 rounded bg-muted motion-safe:animate-pulse" /><div className="h-3 w-2/3 rounded bg-muted motion-safe:animate-pulse" /></div></>}</div>)}
    </div> : passport?.error && !data ? <div role="status" className="grid justify-items-start gap-ui-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-ui-4">
      <p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={passport.retry}>{t('common.retry')}</Button>
    </div> : badges && badgeItems?.length ? <ul className={compact?'m-0 grid list-none gap-2 p-0':'m-0 grid list-none grid-cols-2 gap-ui-3 p-0'}>
      {badgeItems.map(({ code, label, Icon, surface, tint }) => <li key={code} className={`flex min-w-0 ${compact?'items-center gap-3 bg-linear-to-r from-sky-50 to-blue-100 dark:from-sky-950 dark:to-blue-950':'flex-col items-start gap-ui-3'} rounded-ui-lg p-ui-3 ${surface}`}>
        <JourneyBadgeArt Icon={Icon} tint={tint} earned className="w-14"/>
        <span className="wrap-anywhere text-ui-body font-semibold leading-tight text-foreground">{t(label)}</span>
      </li>)}
    </ul> : !badges && trips?.length ? <ul className={`${gridClass} m-0 list-none p-0`}>
      {trips.map((trip,index) => {
        const days=duration(trip.startDate,trip.endDate)
        const tripPhotos=photosFor?.(trip.destination,trip.startDate,trip.endDate) ?? []
        return <li key={trip.id} className={`group relative min-w-0 overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-card transition-colors hover:border-primary/30 ${list ? index%2 ? 'grid rounded-ui-xl @min-[660px]:grid-cols-[minmax(0,1fr)_43%]' : 'grid rounded-ui-xl @min-[660px]:grid-cols-[43%_minmax(0,1fr)]' : ''}`}>
          <div className={`relative overflow-hidden bg-muted ${list?index%2?'min-h-44 @min-[660px]:order-last @min-[660px]:min-h-[258px]':'min-h-44 @min-[660px]:min-h-[258px]':'aspect-[16/8.5]'}`}>
            <TravelCover src={tripPhotos[0]?.url} destination={trip.destination} className="absolute inset-0 size-full transition-transform duration-300 group-hover:scale-[1.025] motion-reduce:transform-none"/>
            <TravelPhotoOpener items={tripPhotos} className="absolute end-3 top-3 z-20" />
            {list && <span className="absolute start-4 top-4 flex items-center gap-2 rounded-full bg-black/55 px-3 py-2 text-ui-label text-white backdrop-blur-sm"><CalendarDays size={16}/>{compactRange(trip.startDate,trip.endDate)}</span>}
            {!list&&days&&<span className="absolute left-2.5 top-2.5 rounded-full bg-white/95 px-2.5 py-1 text-[11px] font-semibold leading-tight text-slate-800">{days}</span>}
            {trip.current&&<span className="absolute bottom-2.5 left-2.5 flex items-center gap-1.5 rounded-full bg-white/95 px-2.5 py-1 text-[11px] font-medium text-emerald-800"><span className="size-1.5 rounded-full bg-emerald-500"/>{t('profile.travelOngoingTrip')}</span>}
          </div>
          <div className={`grid min-w-0 content-start gap-1.5 px-3 py-3 ${list?"content-center gap-4 p-5 @min-[660px]:p-7":compact?["bg-emerald-50 dark:bg-emerald-950/30","bg-orange-50 dark:bg-orange-950/30","bg-pink-50 dark:bg-pink-950/30"][index%3]:""}`}>
            <h3 className={list ? "m-0 wrap-anywhere text-2xl font-bold" : "m-0 wrap-anywhere text-ui-body font-semibold leading-tight text-foreground"}>{onTrip?<button type="button" className="rounded-sm border-0 bg-transparent p-0 text-start font-inherit text-foreground cursor-pointer hover:text-primary focus-visible:outline-2 focus-visible:outline-primary after:absolute after:inset-0 after:rounded-ui-md after:content-[\'\']" onClick={()=>onTrip(trip)}>{trip.title}</button>:trip.title}</h3>
            <p className="m-0 flex min-w-0 items-center gap-1.5 text-ui-caption text-muted-foreground" title={trip.destination}><MapPin size={13} className="shrink-0"/><span className="truncate">{trip.destination}</span></p>
            {list ? <span className="text-ui-label font-medium text-primary">{days}</span> : <p className="m-0 flex min-w-0 items-center gap-1.5 text-ui-caption text-muted-foreground"><CalendarDays size={13} className="shrink-0"/><span className="wrap-anywhere">{compactRange(trip.startDate,trip.endDate)}</span></p>}
            {list&&<svg aria-hidden="true" viewBox="0 0 220 32" className="h-10 w-full max-w-80 text-primary" fill="none" stroke="currentColor"><circle cx="6" cy="23" r="4"/><path d="M10 23L58 6 104 25 164 6 210 17" strokeWidth="2" strokeDasharray="5 4"/><circle cx="58" cy="6" r="4" fill="currentColor"/><circle cx="104" cy="25" r="4" fill="currentColor"/><circle cx="164" cy="6" r="4" fill="currentColor"/><circle cx="214" cy="17" r="4" fill="currentColor"/></svg>}
          </div>
        </li>
      })}
    </ul> : <div className="flex min-h-24 items-center gap-ui-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-ui-4">
      <div className="relative grid h-20 w-28 shrink-0 place-items-center overflow-hidden rounded-ui-md"><TravelCover className="absolute inset-0 size-full"/><span className="relative grid size-9 place-items-center rounded-full bg-white/90 text-slate-700">{badges?<Award size={20}/>:<Compass size={20}/>}</span></div>
      <p className="m-0 text-ui-body text-muted-foreground">{t(available ? (badges ? 'profile.badgesEmpty' : list ? 'profile.noTrips' : 'profile.tripsEmpty') : (badges ? 'profile.badgesUnavailable' : 'profile.tripsUnavailable'))}</p>
    </div>}
  </section>
}