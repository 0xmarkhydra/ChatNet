import { useSearchParams } from 'react-router-dom'
import { Compass, Globe2, MapPin, Map as MapIcon, Route, Images, NotebookPen, ArrowUpRight, Plane } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber, formatUiDate } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import { useTravelPassport } from '../hooks/useTravelPassport'
import type { ProfileRequest } from '../api/profile'
import type { Post } from '../../feed'
import ProfileTravelManager from './ProfileTravelManager'
import ProfileTravelRegions from './ProfileTravelRegions'
import ProfileTravelCollection from './ProfileTravelCollection'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import TravelCover from './TravelCover'
import TravelPassportBanner from './TravelPassportBanner'
import TravelStatArtwork from './TravelStatArtwork'
import TravelAllTrips from './TravelAllTrips'
import TravelJournal from './TravelJournal'
import { parsePostExtras } from '../../feed'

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
 const featured=current??data?.trips?.[0]
 const date=(value:string)=>formatUiDate(value,locale,{dateStyle:'medium',timeZone:'UTC'})
 const memories=posts.filter(p=>Boolean(p.content&&parsePostExtras(p.content).location)&&!p.repostKind&&!p.communityId).reduce((count,post)=>count+(post.attachments??[]).filter(a=>(a.kind==='image'||a.kind==='video')&&Boolean(a.url?.trim())).length,0)
 const stats=[{label:'profile.visitedProvinces',value:data?.provincesVisited,Icon:MapPin,tone:'bg-emerald-50 text-emerald-800'},{label:'profile.visitedCountries',value:data?.countriesCount,Icon:Globe2,tone:'bg-sky-50 text-sky-800'},{label:'profile.sharedTrips',value:data?.tripsCount,Icon:Route,tone:'bg-amber-50 text-amber-800'},{label:'profile.travelMemories',value:checkins.busy||checkins.error?null:memories,Icon:Images,tone:'bg-purple-50 text-purple-800'}] as const
 return <main className="min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-y-contain bg-linear-to-br from-sky-50 via-background to-blue-50 dark:from-background dark:to-background"><div className="mx-auto grid w-full min-w-0 @container max-w-[1440px] content-start gap-3 px-3 pb-24 pt-3 sm:px-5 app-desktop:pb-8">
  <div className="overflow-hidden rounded-ui-xl bg-card shadow-ui-sm">
   <TravelPassportBanner username={username} action={tab==='trips'?null:<ProfileTravelManager request={request} username={username} passport={passport}/>}/>
   <nav aria-label={t('profile.travelJourney')} className="flex min-w-0 gap-1 overflow-x-auto border-t border-solid border-border-subtle bg-card px-2 sm:px-4 [scrollbar-width:none]">{tabs.map(({id,label,Icon})=><Button key={id} type="button" variant="ghost" aria-current={tab===id?'page':undefined} className={cn('relative h-12 min-h-control-touch shrink-0 gap-2 whitespace-nowrap rounded-none border-0 border-b-2 border-solid px-3 sm:flex-1 cursor-pointer focus-visible:ring-inset',tab===id?'border-primary text-primary font-semibold bg-primary/5':'border-transparent text-muted-foreground hover:text-foreground')} onClick={()=>go(id)}><Icon size={17} aria-hidden="true"/>{t(label)}</Button>)}</nav>
  </div>
  {passport.busy&&!data?<div role="status" aria-label={t('common.loading')} className="h-72 rounded-ui-xl bg-muted motion-safe:animate-pulse"/>:passport.error&&!data?<div role="status" className="grid justify-items-start gap-3 rounded-ui-lg bg-card p-5"><p>{t('profile.travelUnavailable')}</p><Button onClick={passport.retry}>{t('common.retry')}</Button></div>:!data?<p>{t('profile.travelUnavailable')}</p>:<>
   {tab==='overview'&&<>
    <div className="grid min-w-0 items-stretch gap-3 @min-[760px]:grid-cols-[minmax(0,1.75fr)_minmax(0,1fr)]">
     <ProfileTravelRegions passport={passport} layout="overview"/>
     <aside className="grid min-w-0 content-start gap-2.5 @min-[760px]:grid-rows-[auto_minmax(100px,1fr)_auto]">
      <div className="grid grid-cols-2 gap-2.5">{stats.map(({label,value,Icon,tone},i)=><button type="button" key={label} className="relative isolate grid min-h-[96px] min-w-0 content-between gap-1 overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-card p-2.5 sm:p-3 text-start text-foreground shadow-ui-sm cursor-pointer transition-colors hover:border-primary/40 hover:bg-accent/30 active:bg-accent/60 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary" onClick={()=>go(i<2?'places':i===2?'trips':'memories')}><span className={cn('grid size-8 place-items-center rounded-ui-md',tone)}><Icon size={19}/></span><TravelStatArtwork kind={i} className="pointer-events-none absolute bottom-0 right-0 -z-10 h-[66px] w-[86px] opacity-90 dark:opacity-30"/><div className="min-w-0"><strong className="block text-[23px] font-bold leading-none tabular-nums">{value==null?'—':formatUiNumber(value,locale)}{i===0&&data.provincesTotal!=null&&<span className="text-ui-label text-muted-foreground"> / {formatUiNumber(data.provincesTotal,locale)}</span>}{i===3&&checkins.more&&value!=null?'+':''}</strong><p className="m-0 mt-1 wrap-anywhere text-ui-caption font-medium">{t(label)}</p></div></button>)}</div>
      {featured?<button type="button" className="relative isolate min-h-[112px] overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-card p-3 shadow-ui-sm text-start text-foreground cursor-pointer transition-colors hover:border-primary/40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary" onClick={()=>go('trips')}><div className="absolute inset-y-0 right-0 -z-10 w-3/5"><TravelCover destination={featured.destination} className="size-full"/><div className="absolute inset-0 bg-linear-to-r from-card via-card/30 to-transparent"/></div><span className="inline-flex rounded-full bg-emerald-50 px-2 py-1 text-ui-caption font-semibold text-emerald-800">{t(current?'profile.travelCurrentTrip':'profile.featuredTrips')}</span><strong className="mt-2 block max-w-[75%] wrap-anywhere text-ui-section">{featured.title}</strong><span className="mt-1 block text-ui-caption text-muted-foreground">{featured.destination}</span><span className="block text-ui-caption text-muted-foreground">{date(featured.startDate)} – {date(featured.endDate)}</span></button>:<button type="button" className="relative isolate min-h-[100px] overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-card p-3.5 shadow-ui-sm text-start text-foreground cursor-pointer transition-colors hover:border-primary/40 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary" onClick={()=>go('trips')}><div className="absolute inset-y-0 right-0 -z-10 w-1/2"><TravelCover destination="Hạ Long" className="size-full"/><div className="absolute inset-0 bg-linear-to-r from-card to-transparent"/></div><Plane size={23} className="text-primary"/><strong className="mt-2 block text-ui-body">{t('profile.noTrips')}</strong><span className="mt-1 inline-flex items-center gap-1 text-ui-label font-medium text-primary">{t('profile.manageTrips')}<ArrowUpRight size={14}/></span></button>}
      <ProfileTravelCollection kind="badges" passport={passport} compact/>
     </aside>
    </div>
    <div className="grid min-w-0 items-stretch gap-3 @min-[760px]:grid-cols-[minmax(0,1.75fr)_minmax(0,1fr)]"><ProfileTravelCollection passport={passport} kind="trips" compact onTrip={()=>go('trips')} tripsOverride={data.trips?.slice(0,3)??undefined} action={<Button variant="ghost" size="sm" className="text-primary hover:text-primary hover:bg-accent cursor-pointer" onClick={()=>go('trips')}>{t('profile.travelViewAll')}<ArrowUpRight size={14}/></Button>}/><ProfileTravelPlaces posts={posts} {...checkins} showMap={false} gallery compact action={<Button variant="ghost" size="sm" className="text-primary hover:text-primary hover:bg-accent cursor-pointer" onClick={()=>go('memories')}>{t('profile.travelViewAll')}<ArrowUpRight size={14}/></Button>}/></div>
   </>}
   {tab==='places'&&<ProfileTravelRegions passport={passport} layout="places"/>}
   {tab==='trips'&&<TravelAllTrips key={sessionKey+':'+username} request={request} username={username} passport={passport}/>}
   {tab==='memories'&&<ProfileTravelPlaces posts={posts} {...checkins} showMap={false} gallery/>}
   {tab==='timeline'&&<TravelJournal passport={passport}/>}
  </>}
 </div></main>
}