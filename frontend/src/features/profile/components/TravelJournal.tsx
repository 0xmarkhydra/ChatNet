import { useMemo, useState } from 'react'
import { CalendarDays, Globe2, MapPin, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { CheckInEntry } from '../utils/travelEntries'
import { groupTravelJournal, projectTravelJournal, type JournalFilter } from '../utils/travelJournal'
import type { Post } from '../../feed'
import type { TravelTrip } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const EMPTY_CHECKINS: readonly CheckInEntry[] = []
const icons = {
 'profile.travelLoadedCheckins': MapPin,
 'profile.visitedProvinces': MapPin,
 'profile.visitedCountries': Globe2,
 'profile.travelTripStart': Route,
 'profile.travelTripEnd': Route,
}
const filters=[['all','profile.travelFilterAll'],['checkins','profile.travelLoadedCheckins'],['places','profile.travelPlaces'],['trips','profile.travelTrips']] as const

export default function TravelJournal({passport,checkins=EMPTY_CHECKINS,trips,onOpen}:{passport:TravelPassportState;checkins?:readonly CheckInEntry[];trips?:TravelTrip[];onOpen?:(post:Post)=>void}){
 const t=useUiTranslation(),locale=useUiLocale()
 const [year,setYear]=useState('')
 const [kindFilter,setKindFilter]=useState<JournalFilter>('all')
 const {data,catalog}=passport
 const today=new Date().toISOString().slice(0,10)
 const projection=useMemo(()=>projectTravelJournal({checkins,data,catalog,trips,locale,today}),[checkins,data,catalog,trips,locale,today])
 const {events,years,byId}=projection
 const {effectiveYear,groups}=useMemo(()=>groupTravelJournal(projection,year,kindFilter),[projection,year,kindFilter])
 return <section className="grid min-w-0 gap-4 rounded-ui-lg border border-solid border-border-subtle bg-card p-4">
 <header className="flex flex-wrap items-center justify-between gap-2"><h2 className="m-0 flex items-center gap-2 text-ui-section font-bold"><CalendarDays size={20} className="text-primary"/>{t('profile.travelJournal')}</h2><select aria-label={t('profile.travelJournal')} value={effectiveYear} onChange={event=>setYear(event.target.value)} className="min-h-control-touch rounded-ui-md border border-solid border-border-subtle bg-card px-3 text-ui-body text-foreground"><option value="">{t('profile.travelFilterAll')}</option>{years.map(value=><option key={value}>{value}</option>)}</select></header>
 <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={kindFilter===id?'secondary':'outline'} aria-pressed={kindFilter===id} onClick={()=>setKindFilter(id)}>{t(label)}</Button>)}</div>
 {groups.size?Array.from(groups,([month,items])=><section key={month} className="relative ms-3 grid gap-3 border-s-2 border-solid border-primary/20 ps-5"><h3 className="m-0 text-ui-body font-semibold text-primary">{formatUiDate(month+'-01',locale,{month:'long',year:'numeric',timeZone:'UTC'})}</h3>{items.map(({id,title,date,kind})=>{const Icon=icons[kind];return <article key={id} className="relative flex flex-wrap items-center gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-3"><span aria-hidden="true" className="absolute -start-6.75 top-5 size-3 rounded-full border-2 border-solid border-primary bg-card"/><time dateTime={date} className="min-w-12 text-center text-ui-caption text-muted-foreground"><strong className="block text-ui-display text-foreground">{formatUiDate(date,locale,{day:'2-digit',timeZone:'UTC'})}</strong>{formatUiDate(date,locale,{month:'short',timeZone:'UTC'})}</time><span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-accent text-primary"><Icon size={19}/></span><div className="grid min-w-0 flex-1 gap-1"><span className="text-ui-caption text-muted-foreground">{t(kind)}</span>{byId.has(id)&&onOpen?<button type="button" className="wrap-anywhere text-start text-ui-body font-semibold text-primary underline" onClick={()=>{const post=byId.get(id);if(post)onOpen(post)}}>{title}</button>:<strong className="wrap-anywhere text-ui-body">{title}</strong>}</div></article>})}</section>):<p className="text-ui-body text-muted-foreground">{t(events.length?'profile.travelNoResults':'profile.travelEmpty')}</p>}
 </section>
}
