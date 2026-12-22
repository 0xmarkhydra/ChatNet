import { useState } from 'react'
import { CalendarDays, Globe2, MapPin, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { checkInEntries } from '../utils/travelEntries'
import type { Post } from '../../feed'
import type { TravelTrip } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'

export default function TravelJournal({passport,posts=[],trips,onOpen}:{passport:TravelPassportState;posts?:Post[];trips?:TravelTrip[];onOpen?:(post:Post)=>void}){
 const t=useUiTranslation(),locale=useUiLocale()
 const [year,setYear]=useState('')
 const [kindFilter,setKindFilter]=useState<'all'|'checkins'|'places'|'trips'>('all')
 const data=passport.data
 const names=new Map(passport.catalog?.provinces.map(p=>[p.code,p.name]))
 const regions=new Intl.DisplayNames([locale],{type:'region',fallback:'code'})
 const checkins=checkInEntries(posts)
 const byId=new Map(checkins.map(({post})=>['checkin:'+post.id,post]))
 const events=[...checkins.map(({post,label})=>({id:'checkin:'+post.id,title:label,date:post.createdAt,kind:'profile.travelLoadedCheckins' as const,Icon:MapPin})),...(data?.provinces??[]).map(v=>({id:'p'+v.code,title:names.get(v.code)??v.code,date:v.firstVisitedAt,kind:'profile.visitedProvinces' as const,Icon:MapPin})),...(data?.countries??[]).map(v=>({id:'c'+v.code,title:/^[A-Z]{2}$/.test(v.code)?regions.of(v.code)??v.code:v.code,date:v.firstVisitedAt,kind:'profile.visitedCountries' as const,Icon:Globe2})),...(trips??data?.trips??[]).filter(v=>v.startDate<=new Date().toISOString().slice(0,10)).flatMap(v=>[{id:'s'+v.id,title:v.title,date:v.startDate,kind:'profile.travelTripStart' as const,Icon:Route},...(v.endDate<=new Date().toISOString().slice(0,10)?[{id:'e'+v.id,title:v.title,date:v.endDate,kind:'profile.travelTripEnd' as const,Icon:Route}]:[])])].filter(event=>Number.isFinite(Date.parse(event.date))).sort((a,b)=>Date.parse(b.date)-Date.parse(a.date))
 const years=[...new Set(events.map(event=>new Date(event.date).getUTCFullYear().toString()))]
 const groups=new Map<string,typeof events>()
 const effectiveYear=years.includes(year)?year:''
 const filters=[['all','profile.travelFilterAll'],['checkins','profile.travelLoadedCheckins'],['places','profile.travelPlaces'],['trips','profile.travelTrips']] as const
 for(const event of events){const key=new Date(event.date).toISOString().slice(0,7);if((!effectiveYear||key.startsWith(effectiveYear))&&(kindFilter==='all'||(kindFilter==='checkins'&&event.kind==='profile.travelLoadedCheckins')||(kindFilter==='places'&&(event.kind==='profile.visitedCountries'||event.kind==='profile.visitedProvinces'))||(kindFilter==='trips'&&(event.kind==='profile.travelTripStart'||event.kind==='profile.travelTripEnd')))){const list=groups.get(key)??[];list.push(event);groups.set(key,list)}}
 return <section className="grid min-w-0 gap-4 rounded-ui-lg border border-solid border-border-subtle bg-card p-4">
 <header className="flex flex-wrap items-center justify-between gap-2"><h2 className="m-0 flex items-center gap-2 text-ui-section font-bold"><CalendarDays size={20} className="text-primary"/>{t('profile.travelJournal')}</h2><select aria-label={t('profile.travelJournal')} value={effectiveYear} onChange={event=>setYear(event.target.value)} className="min-h-control-touch rounded-ui-md border border-solid border-border-subtle bg-card px-3 text-ui-body text-foreground"><option value="">{t('profile.travelFilterAll')}</option>{years.map(value=><option key={value}>{value}</option>)}</select></header>
 <div className="flex flex-wrap gap-2">{filters.map(([id,label])=><Button key={id} size="sm" variant={kindFilter===id?'secondary':'outline'} aria-pressed={kindFilter===id} onClick={()=>setKindFilter(id)}>{t(label)}</Button>)}</div>
 {groups.size?Array.from(groups,([month,items])=><section key={month} className="relative ms-3 grid gap-3 border-s-2 border-solid border-primary/20 ps-5"><h3 className="m-0 text-ui-body font-semibold text-primary">{formatUiDate(month+'-01',locale,{month:'long',year:'numeric',timeZone:'UTC'})}</h3>{items.map(({id,title,date,kind,Icon})=><article key={id} className="relative flex flex-wrap items-center gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-3"><span aria-hidden="true" className="absolute -start-[27px] top-5 size-3 rounded-full border-2 border-solid border-primary bg-card"/><time dateTime={date} className="min-w-12 text-center text-ui-caption text-muted-foreground"><strong className="block text-ui-display text-foreground">{formatUiDate(date,locale,{day:'2-digit',timeZone:'UTC'})}</strong>{formatUiDate(date,locale,{month:'short',timeZone:'UTC'})}</time><span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-accent text-primary"><Icon size={19}/></span><div className="grid min-w-0 flex-1 gap-1"><span className="text-ui-caption text-muted-foreground">{t(kind)}</span>{byId.has(id)&&onOpen?<button type="button" className="wrap-anywhere text-start text-ui-body font-semibold text-primary underline" onClick={()=>{const post=byId.get(id);if(post)onOpen(post)}}>{title}</button>:<strong className="wrap-anywhere text-ui-body">{title}</strong>}</div></article>)}</section>):<p className="text-ui-body text-muted-foreground">{t(events.length?'profile.travelNoResults':'profile.travelEmpty')}</p>}
 </section>
}