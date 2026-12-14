import { MapPinned, ArrowUpRight, Images, Film, ImageOff } from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { parseMapCheckIn, parsePostExtras, type Post } from '../../feed'
import ProfileFootprintMap from './ProfileFootprintMap'
import { Button } from '@/shared/ui/button'
import TravelCover from './TravelCover'
import { checkInEntries } from '../utils/travelEntries'

function MemoryThumbnail({url,kind,label}:{url:string;kind:'image'|'video';label:string}) {
  const [failedUrl,setFailedUrl]=useState<string|null>(null)
  if(failedUrl===url)return <span className="grid size-full place-items-center bg-muted text-muted-foreground"><ImageOff size={24} aria-hidden="true"/></span>
  return kind==='image'
    ? <img src={url} alt={label} loading="lazy" decoding="async" onError={()=>setFailedUrl(url)} className="size-full object-cover transition-transform duration-300 group-hover:scale-105 motion-reduce:transform-none"/>
    : <><video src={url} preload="metadata" muted onError={()=>setFailedUrl(url)} className="size-full object-cover"/><span className="absolute bottom-2 right-2 grid size-8 place-items-center rounded-full bg-slate-900/70 text-white"><Film size={16} aria-hidden="true"/></span></>
}

type Props = {
  showMap?: boolean
  gallery?:boolean
  compact?:boolean
  action?:ReactNode
  posts: Post[]
  busy: boolean
  error: string
  more: boolean
  onRetry: () => void
  onMore: () => void
  onOpen: (post: Post) => void
}

export default function ProfileTravelPlaces({ posts, busy, error, more, onRetry, onMore, onOpen, showMap = true, gallery=false, compact=false, action }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [filter,setFilter]=useState<'all'|'image'|'video'>('all')
  // Only intentional check-ins, never the publishing device's GPS location.
  const entries = gallery ? checkInEntries(posts) : posts.flatMap(post => {
    const location = post.content ? parsePostExtras(post.content).location : ''
    if (!location || (gallery&&(post.repostKind||post.communityId))) return []
    const pin = parseMapCheckIn(location)
    return [{ post, label: pin?.name ?? location, pin }]
  })
  const pins = Array.from(new Map(entries.flatMap(({ pin }) =>
    pin ? [[`${pin.latitude},${pin.longitude}`, pin] as const] : [],
  )).values())
  const media=entries.flatMap(({post,label})=>(post.attachments??[]).filter(a=>(a.kind==='image'||a.kind==='video')&&Boolean(a.url?.trim())).map((a,index)=>({post,label,a,index})))
  const visibleMedia=media.filter(({a})=>filter==='all'||a.kind===filter)
  return <section className="grid min-w-0 content-start gap-3 rounded-ui-lg border border-solid border-border-subtle bg-card p-3.5 shadow-ui-sm">
    <header className="flex min-w-0 items-center justify-between gap-2"><div className="flex min-w-0 items-center gap-2">
      {gallery?<Images size={22} className="shrink-0 text-violet-600"/>:<MapPinned size={22} className="shrink-0 text-primary"/>}
      <h2 className="m-0 text-ui-section font-bold">{t(gallery?'profile.travelMemories':showMap ? 'profile.footprint' : 'profile.travelLoadedCheckins')}</h2></div>{action}</header>
    {showMap && (pins.length > 0 || (!busy && !error) ? <ProfileFootprintMap pins={pins} /> : (
      <div role={busy ? 'status' : undefined} aria-busy={busy} aria-label={busy ? t('profile.travelPlaces') : undefined}>
        <div aria-hidden="true" className={`aspect-[2.2] w-full rounded-ui-lg bg-accent ${busy ? 'motion-safe:animate-pulse' : ''}`} />
      </div>
    ))}
    {gallery&&!compact&&<div className="flex flex-wrap gap-2">{(['all','image','video'] as const).map(kind=><Button key={kind} size="sm" variant={filter===kind?'secondary':'outline'} aria-pressed={filter===kind} className={filter===kind?'bg-accent text-primary cursor-pointer':'text-muted-foreground hover:text-foreground cursor-pointer'} onClick={()=>setFilter(kind)}>{t(kind==='all'?'profile.travelFilterAll':kind==='image'?'profile.travelFilterPhotos':'profile.travelFilterVideos')}</Button>)}</div>}
    {gallery&&visibleMedia.length>0&&<div className={compact?'grid grid-flow-col auto-cols-fr gap-2.5':'grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-4'}>{(compact?visibleMedia.slice(0,3):visibleMedia).map(({post,label,a,index})=><button type="button" key={post.id+':'+index} aria-label={label} onClick={()=>onOpen(post)} className={`group relative ${compact?visibleMedia.length===1?"flex items-center text-start h-36 gap-4 pe-3":"h-36 sm:h-44":"aspect-[4/5]"} min-w-0 overflow-hidden rounded-ui-md border-0 bg-muted p-0 cursor-pointer focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary`}><span className={compact&&visibleMedia.length===1?"relative h-full w-2/5 shrink-0":"block size-full"}><MemoryThumbnail url={a.url??''} kind={a.kind==='video'?'video':'image'} label={label}/></span>{compact&&visibleMedia.length===1?<span className="grid min-w-0 flex-1 gap-2 text-foreground"><strong className="truncate text-ui-section">{label}</strong><time className="text-ui-caption text-muted-foreground" dateTime={post.createdAt}>{formatUiDate(post.createdAt,locale,{dateStyle:"long"})}</time><ArrowUpRight className="text-primary" size={18}/></span>:compact&&<span className="absolute bottom-2 start-2 max-w-[85%] truncate rounded-ui-md bg-black/55 px-2 py-1 text-ui-caption font-medium text-white backdrop-blur-sm">{label}</span>}</button>)}</div>}
    {!gallery&&entries.length>0&&<ul className="m-0 grid min-w-0 list-none grid-flow-col auto-cols-[min(72%,190px)] gap-3 overflow-x-auto snap-x snap-proximity overscroll-x-contain p-0 pb-1 [scrollbar-width:none]">{entries.map(({post,label})=>{
      const image=post.attachments?.find(item=>item.kind==='image'&&Boolean(item.url?.trim()))
      return <li key={post.id} className="min-w-0 snap-start"><button type="button" onClick={()=>onOpen(post)} className="group block w-full overflow-hidden rounded-ui-md border border-solid border-border-subtle bg-card p-0 text-start text-foreground cursor-pointer"><div className="relative aspect-[4/3] overflow-hidden">{image?<img src={image.url} alt="" loading="lazy" className="size-full object-cover"/>:<TravelCover destination={label} className="size-full"/>}<span className="absolute bottom-2 right-2 grid size-7 place-items-center rounded-full bg-white/90 text-slate-700"><ArrowUpRight size={14}/></span></div><div className="grid gap-1.5 p-3"><strong className="wrap-anywhere text-ui-body">{label}</strong><time dateTime={post.createdAt} className="text-ui-caption text-muted-foreground">{formatUiDate(post.createdAt,locale,{dateStyle:'medium'})}</time></div></button></li>
    })}</ul>}
    {busy && (gallery || pins.length > 0) && <div role="status" aria-busy="true" aria-label={t('profile.travelPlaces')}><div aria-hidden="true" className="h-12 rounded-ui-md bg-accent motion-safe:animate-pulse" /></div>}
    {error && <div role="status"><p>{error}</p><Button onClick={onRetry}>{t('common.retry')}</Button></div>}
    {!error && !busy && (gallery?visibleMedia.length===0:entries.length === 0) && <div className="flex items-center gap-3 rounded-ui-lg bg-muted/30 p-3"><div className="relative grid h-20 w-28 shrink-0 place-items-center overflow-hidden rounded-ui-md"><TravelCover className="absolute inset-0 size-full"/><span className="relative grid size-9 place-items-center rounded-full bg-white/90 text-slate-700"><Images size={19}/></span></div><p className="m-0 text-ui-label text-muted-foreground">{t(gallery?'profile.travelNoMedia':'profile.travelEmpty')}</p></div>}
    {more && !error && !compact && <Button disabled={busy} onClick={onMore}>{t('profile.loadOlderPosts')}</Button>}
  </section>
}