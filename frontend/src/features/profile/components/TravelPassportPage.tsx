import { useSearchParams, Link } from 'react-router-dom'
import { Compass, Globe2, MapPin, Map as MapIcon, Route, Images, NotebookPen, ArrowUpRight } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber, formatUiDate } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { profilePath } from '@/shared/utils/profilePath'
import { cn } from '@/shared/lib/utils'
import { useTravelPassport } from '../hooks/useTravelPassport'
import type { ProfileRequest } from '../api/profile'
import type { Post } from '../../feed'
import ProfileTravelManager from './ProfileTravelManager'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import TravelCover from './TravelCover'

const tabs=[
 {id:'overview',label:'profile.travelOverview',Icon:Compass},
 {id:'places',label:'profile.travelPlaces',Icon:MapIcon},
 {id:'trips',label:'profile.travelTrips',Icon:Route},
 {id:'memories',label:'profile.travelMemories',Icon:Images},
 {id:'timeline',label:'profile.travelJournal',Icon:NotebookPen}
] as const
type TravelTab=typeof tabs[number]['id']
export function travelTab(value:string|null):TravelTab {return tabs.find(tab=>tab.id===value)?.id??'overview'}
type Props={request:ProfileRequest;username:string;sessionKey:string;posts:Post[];busy:boolean;error:string;more:boolean;onRetry:()=>void;onMore:()=>void;onOpen:(post:Post)=>void}
export default function TravelPassportPage({request,username,sessionKey,posts,...checkins}:Props){
 const t=useUiTranslation(),locale=useUiLocale()
 const [params,setParams]=useSearchParams()
 const tab=travelTab(params.get('tab'))
 const go=(next:TravelTab)=>setParams(previous=>{const p=new URLSearchParams(previous);p.set('tab',next);return p})
 const passport=useTravelPassport({request,username,sessionKey,owner:true,enabled:true,revision:JSON.stringify(posts.map(p=>[p.id,p.visibility,p.content,p.publishLocation]))})
 const data=passport.data,current=data?.currentTrip
 const date=(value:string)=>formatUiDate(value,locale,{dateStyle:'medium',timeZone:'UTC'})
 const names=new Map(passport.catalog?.provinces.map(p=>[p.code,p.name]))
 const regions=new Intl.DisplayNames([locale],{type:'region',fallback:'code'})
 const events=[...(data?.provinces??[]).map(v=>({id:'p'+v.code,title:names.get(v.code)??v.code,date:v.firstVisitedAt,kind:'profile.visitedProvinces' as const})),...(data?.countries??[]).map(v=>({id:'c'+v.code,title:/^[A-Z]{2}$/.test(v.code)?regions.of(v.code)??v.code:v.code,date:v.firstVisitedAt,kind:'profile.visitedCountries' as const})),...(data?.trips??[]).map(v=>({id:'t'+v.id,title:v.title,date:v.startDate,kind:'profile.travelTrips' as const}))].sort((a,b)=>Date.parse(b.date)-Date.parse(a.date))
 const stats=[{label:'profile.visitedProvinces',value:data?.provincesVisited,Icon:MapPin,tone:'bg-emerald-50 text-emerald-800'},{label:'profile.visitedCountries',value:data?.countriesCount,Icon:Globe2,tone:'bg-sky-50 text-sky-800'},{label:'profile.sharedTrips',value:data?.tripsCount,Icon:Route,tone:'bg-amber-50 text-amber-800'}] as const
 return <main className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-y-contain bg-background"><div className="mx-auto grid w-full min-w-0 max-w-[1180px] content-start gap-4 px-4 pb-24 pt-5 sm:px-6 app-desktop:pb-8">
  <header className="flex flex-wrap items-center justify-between gap-3"><div><h1 className="m-0 text-[clamp(25px,3vw,34px)] font-bold tracking-tight">{t('profile.travelJourney')}</h1><Link to={profilePath(username)} className="mt-1 inline-flex items-center gap-1 text-ui-caption text-muted-foreground hover:text-primary">@{username}<ArrowUpRight size={13}/></Link></div><ProfileTravelManager request={request} username={username} passport={passport}/></header>
  <nav aria-label={t('profile.travelJourney')} className="sticky top-0 z-10 flex min-w-0 gap-1 overflow-x-auto rounded-ui-lg border border-solid border-border-subtle bg-card p-1 shadow-ui-sm [scrollbar-width:none]">{tabs.map(({id,label,Icon})=><Button key={id} type="button" variant="ghost" aria-current={tab===id?'page':undefined} className={cn('min-h-control-touch shrink-0 gap-2 whitespace-nowrap rounded-ui-md px-3 sm:flex-1',tab===id&&'bg-accent text-primary')} onClick={()=>go(id)}><Icon size={17} aria-hidden="true"/>{t(label)}</Button>)}</nav>
  {passport.busy&&!data?<div role="status" aria-label={t('common.loading')} className="h-72 rounded-ui-xl bg-muted motion-safe:animate-pulse"/>:passport.error&&!data?<div role="status" className="grid justify-items-start gap-3 rounded-ui-lg bg-card p-5"><p>{t('profile.travelUnavailable')}</p><Button onClick={passport.retry}>{t('common.retry')}</Button></div>:!data?<p>{t('profile.travelUnavailable')}</p>:<>
   {tab==='overview'&&<>
    <div className="grid min-w-0 gap-4 lg:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
      <div className="relative isolate flex min-h-[260px] items-end overflow-hidden rounded-ui-xl bg-slate-800 text-white"><TravelCover destination={current?.destination??'Hạ Long'} className="absolute inset-0 size-full"/><div className="absolute inset-0 bg-linear-to-t from-slate-950/85 via-slate-950/10 to-transparent"/>{current&&<span className="absolute start-4 top-4 rounded-full bg-white/95 px-3 py-1.5 text-ui-caption font-semibold text-emerald-800">{t('profile.travelCurrentTrip')}</span>}<div className="relative grid gap-2 p-5 sm:p-6"><strong className="wrap-anywhere text-[clamp(24px,3vw,34px)] font-bold leading-tight">{current?.title??t('profile.travelJourney')}</strong><p className="m-0 text-ui-label text-white/90">{current?current.destination+' · '+date(current.startDate)+' – '+date(current.endDate):t('profile.travelPlaces')+' · '+t('profile.travelMemories')}</p><Button variant="secondary" size="sm" className="w-fit" onClick={()=>go(current?'trips':'places')}>{t(current?'profile.travelTrips':'profile.travelPlaces')}</Button></div></div>
      <div className="grid min-w-0 grid-cols-2 gap-3">{stats.map(({label,value,Icon,tone})=><div key={label} className="grid content-between gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4"><span className={cn('grid size-10 place-items-center rounded-ui-md',tone)}><Icon size={20}/></span><div><strong className="text-[30px] font-bold leading-none tabular-nums">{value==null?'—':formatUiNumber(value,locale)}</strong><p className="m-0 mt-1 text-ui-label font-medium">{t(label)}</p></div></div>)}<Button variant="outline" className="h-auto min-w-0 flex-col items-start justify-between gap-3 whitespace-normal rounded-ui-lg p-4" onClick={()=>go('memories')}><span className="grid size-10 place-items-center rounded-ui-md bg-purple-50 text-purple-800"><Images size={20}/></span><span className="text-ui-label">{t('profile.travelMemories')}</span></Button></div>
    </div>
    <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,1fr)_280px]"><ProfileTravelRegions passport={passport}/><ProfileTravelCollection kind="badges" passport={passport}/></div>
    <ProfileTravelCollection passport={passport} kind="trips"/><ProfileTravelPlaces posts={posts} {...checkins} showMap={false}/>
   </>}
   {tab==='places'&&<ProfileTravelRegions passport={passport}/>}
   {tab==='trips'&&<ProfileTravelCollection passport={passport} kind="trips"/>}
   {tab==='memories'&&<ProfileTravelPlaces posts={posts} {...checkins} showMap={false}/>}
   {tab==='timeline'&&<section className="grid gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4"><h2 className="m-0 text-ui-section font-bold">{t('profile.travelJournal')}</h2>{events.length?events.map(item=><div key={item.id} className="flex min-w-0 items-center gap-3 border-b border-border-subtle py-3"><span className="grid size-9 shrink-0 place-items-center rounded-full bg-accent text-primary"><MapPin size={16}/></span><div className="grid min-w-0 flex-1 gap-1"><span className="text-ui-caption text-muted-foreground">{t(item.kind)}</span><strong className="wrap-anywhere text-ui-body">{item.title}</strong></div><time dateTime={item.date} className="text-ui-caption text-muted-foreground">{date(item.date)}</time></div>):<p className="text-muted-foreground">{t('profile.travelEmpty')}</p>}</section>}
  </>}
 </div></main>
}
