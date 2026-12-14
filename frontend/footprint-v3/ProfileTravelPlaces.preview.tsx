import { MapPinned, MapPin, CalendarDays, ArrowUpRight, ChevronLeft, ChevronRight } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'
import ProfileFootprintMap from './ProfileFootprintMap'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { TravelCover } from 'virtual:travel-preview-cover'
import { fakeCheckins } from 'virtual:travel-preview-fixtures'

type Props = {showMap?:boolean; posts:Post[]; busy:boolean; error:string; more:boolean; onRetry:()=>void; onMore:()=>void; onOpen:(post:Post)=>void; demo?:boolean}
type MockCheckin=ReturnType<typeof fakeCheckins>[number]
export default function ProfileTravelPlaces({posts,busy,error,more,onRetry,onMore,onOpen,showMap=true,demo=false}:Props){
 const t=useUiTranslation(),locale=useUiLocale(),vi=locale.toLowerCase().startsWith('vi')
 const [selected,setSelected]=useState<MockCheckin|null>(null)
 const rail=useRef<HTMLDivElement>(null)
 const [edges,setEdges]=useState({prev:false,next:false})
 useEffect(()=>{const el=rail.current;if(!demo||!el)return;const update=()=>{const prev=el.scrollLeft>2,next=el.scrollLeft+el.clientWidth<el.scrollWidth-2;setEdges(old=>old.prev===prev&&old.next===next?old:{prev,next})};const ro=new ResizeObserver(update);ro.observe(el);el.addEventListener('scroll',update,{passive:true});update();return()=>{ro.disconnect();el.removeEventListener('scroll',update)}},[demo])
 const move=(direction:number)=>{const el=rail.current;if(!el)return;const step=(el.firstElementChild?.getBoundingClientRect().width??190)+(Number.parseFloat(getComputedStyle(el).columnGap)||0);el.scrollBy({left:direction*step*Math.max(1,Math.floor(el.clientWidth/step)),behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth'})}
 const entries=posts.flatMap(post=>{const location=post.content?parsePostExtras(post.content).location:'';if(!location)return [];const pin=parseMapCheckIn(location);return [{post,label:pin?.name??location,pin}]})
 const pins=Array.from(new Map(entries.flatMap(({pin})=>pin?[[`${pin.latitude},${pin.longitude}`,pin] as const]:[])).values())
 const samples=demo?fakeCheckins():[]
 const format=(value:string)=>new Intl.DateTimeFormat(locale,{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}).format(new Date(value+'T00:00:00Z'))
 return <section className="@container grid min-w-0 gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-4">
   <header className="flex items-center justify-between gap-2">
    <div className="min-w-0"><h2 className="m-0 text-ui-section font-bold text-foreground">{showMap?t('profile.footprint'):vi?'Check-in nổi bật':'Check-in highlights'}</h2><p className="m-0 mt-1 text-ui-caption text-muted-foreground">{demo?(vi?'Kỷ niệm từ bài viết · Dữ liệu mẫu':'Post memories · Sample data'):t('profile.travelLoadedCheckins')}</p></div>
    <div className="flex shrink-0 items-center gap-1"><span className="text-ui-caption tabular-nums text-muted-foreground">{demo?samples.length:entries.length}</span>{demo&&(edges.prev||edges.next)&&<><Button variant="ghost" size="icon" className="size-control-sm rounded-full" disabled={!edges.prev} aria-label={vi?'Check-in trước':'Previous check-ins'} onClick={()=>move(-1)}><ChevronLeft size={18}/></Button><Button variant="ghost" size="icon" className="size-control-sm rounded-full" disabled={!edges.next} aria-label={vi?'Check-in tiếp theo':'Next check-ins'} onClick={()=>move(1)}><ChevronRight size={18}/></Button></>}</div>
   </header>
   {showMap&&<ProfileFootprintMap pins={pins}/>}
   {demo?<div ref={rail} dir="ltr" className="grid min-w-0 grid-flow-col auto-cols-[min(72%,190px)] gap-2.5 overflow-x-auto snap-x snap-proximity overscroll-x-contain pb-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
      {samples.map(item=><button key={item.id} type="button" onClick={()=>setSelected(item)} className="group min-w-0 snap-start overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-card p-0 text-start text-foreground cursor-pointer hover:border-primary/40 focus-visible:outline-2 focus-visible:outline-primary">
        <div className="relative aspect-[4/3] overflow-hidden bg-muted"><TravelCover scene={item.scene} className="size-full transition-transform duration-300 group-hover:scale-105 motion-reduce:transform-none"/><span className="absolute bottom-2 right-2 grid size-7 place-items-center rounded-full bg-white/90 text-slate-700"><ArrowUpRight size={14}/></span></div>
        <div className="grid gap-1.5 px-2.5 py-2.5"><strong className="truncate text-ui-body leading-tight">{item.title}</strong><span className="truncate text-ui-caption text-muted-foreground">{item.place}</span><span className="text-ui-caption text-muted-foreground">{format(item.date)}</span></div>
      </button>)}
   </div>:entries.length>0?<ul className="m-0 grid grid-cols-1 @sm:grid-cols-2 list-none gap-2 p-0">{entries.map(({post,label})=><li key={post.id}><button type="button" onClick={()=>onOpen(post)} className="flex w-full min-w-0 items-center gap-3 rounded-ui-md border border-solid border-border-subtle bg-card px-3 py-3 text-start text-foreground cursor-pointer hover:bg-muted"><span className="grid size-9 shrink-0 place-items-center rounded-ui-sm bg-accent text-primary"><MapPin size={17}/></span><strong className="min-w-0 flex-1 wrap-anywhere text-ui-body">{label}</strong><ArrowUpRight size={16} className="shrink-0 text-muted-foreground"/></button></li>)}</ul>:null}
   {!demo&&busy&&<div role="status" aria-busy="true" aria-label={t('common.loading')} className="h-16 rounded-ui-md bg-muted motion-safe:animate-pulse"/>}
   {!demo&&error&&<div role="status"><p>{error}</p><Button onClick={onRetry}>{t('common.retry')}</Button></div>}
   {!demo&&!error&&!busy&&entries.length===0&&<div className="flex items-center gap-3 rounded-ui-md bg-muted/40 p-3 text-ui-label text-muted-foreground"><MapPinned size={20} className="shrink-0"/>{t('profile.travelEmpty')}</div>}
   {!demo&&more&&!error&&<Button variant="ghost" disabled={busy} onClick={onMore}>{t('profile.loadOlderPosts')}</Button>}
   <Dialog open={selected!=null} onOpenChange={open=>{if(!open)setSelected(null)}}><DialogContent className="max-w-lg" aria-describedby={undefined}>{selected&&<><DialogTitle>{selected.title}</DialogTitle><div className="overflow-hidden rounded-ui-lg"><TravelCover scene={selected.scene} className="block aspect-[2/1] w-full"/></div><div className="grid gap-2"><span className="flex items-center gap-2 text-ui-label text-muted-foreground"><MapPin size={15}/>{selected.place}</span><span className="flex items-center gap-2 text-ui-caption text-muted-foreground"><CalendarDays size={15}/>{format(selected.date)}</span><p className="m-0 text-ui-body">{selected.caption}</p><p className="m-0 text-ui-caption text-muted-foreground">{vi?'Bài viết minh họa từ FakeAPI':'FakeAPI sample post'}</p></div></>}</DialogContent></Dialog>
 </section>
}