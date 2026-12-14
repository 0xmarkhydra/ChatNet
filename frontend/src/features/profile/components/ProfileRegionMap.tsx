import { useEffect, useId, useRef, useState, type ReactNode } from 'react'
import { Maximize2, Plus, Minus, MapPin, Map as MapIcon, Route, CalendarDays, LocateFixed, ChevronRight, ChevronLeft, Landmark, Sailboat, Mountain, Wheat, Crown, Waves, TreePalm, Trees, Building2, Flower2, Anchor, Globe2, type LucideIcon } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { cn } from '@/shared/lib/utils'
import type { TravelPassport, TravelCatalog } from '../api/travelPassport'
import boundaries from '../assets/travel-boundaries.json'
import type { Map as LibreMap, Marker as LibreMarker } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'

type Mode = 'vietnam' | 'world'

type DestinationTheme = { icon: LucideIcon; bg: string; ink: string; sky: string; land: string; water: string; art: string }
const themes: Record<string, DestinationTheme> = {
  '01': {icon:Landmark,bg:'#fff6e9',ink:'#b45a27',sky:'#fbd9a0',land:'#84b384',water:'#8ebbc4',art:'temple'},
  '22': {icon:Sailboat,bg:'#e9f9fa',ink:'#087f9a',sky:'#bce7f3',land:'#4a9b80',water:'#47b8bf',art:'bay'},
  '37': {icon:Mountain,bg:'#eff8e9',ink:'#477b33',sky:'#d8efc3',land:'#72a95e',water:'#8ccac2',art:'karst'},
  '15': {icon:Wheat,bg:'#fff8e5',ink:'#9b7715',sky:'#e5edc5',land:'#7fa34c',water:'#c6d991',art:'terraces'},
  '46': {icon:Crown,bg:'#f4edfc',ink:'#8653b0',sky:'#dcc7f1',land:'#a58ec4',water:'#9fbde5',art:'palace'},
  '48': {icon:Waves,bg:'#edf6ff',ink:'#2375b9',sky:'#c8e9ff',land:'#9cc9c8',water:'#64b2df',art:'bridge'},
  '56': {icon:TreePalm,bg:'#eaf9f6',ink:'#198370',sky:'#b9e9f2',land:'#78b38a',water:'#63cbd0',art:'beach'},
  '68': {icon:Trees,bg:'#eaf5ee',ink:'#327b56',sky:'#c2e5dd',land:'#5a9b79',water:'#b1d8c9',art:'forest'},
  '79': {icon:Building2,bg:'#fff2e8',ink:'#b85b31',sky:'#fbd6bd',land:'#b2bb9a',water:'#91c5d4',art:'city'},
  '92': {icon:Flower2,bg:'#e9f9f5',ink:'#b75889',sky:'#c8efeb',land:'#75b58b',water:'#61bfbd',art:'boat'},
  '96': {icon:Waves,bg:'#e9f7f3',ink:'#197c86',sky:'#c2e9ed',land:'#64a77e',water:'#60bec9',art:'cape'},
  '31': {icon:Anchor,bg:'#edf3ff',ink:'#655bb1',sky:'#c9ddf6',land:'#91afb7',water:'#68a8cf',art:'port'},
}
const countryThemes: Record<string, DestinationTheme> = {
  VN: {...themes['01']}, TH: {...themes['46'],art:'palace',ink:'#b28a2c',bg:'#fff7e5'},
  SG: {...themes['79'],art:'city',bg:'#fff0ed'}, JP: {...themes['15'],art:'mountain',bg:'#fdf0f3',ink:'#b65a72'},
  KR: {...themes['46'],art:'temple',bg:'#eef2fc',ink:'#5570ab'},
}
const defaultTheme: DestinationTheme = {icon:Globe2,bg:'#edf4fa',ink:'#4d7695',sky:'#d5e8f4',land:'#87ac9c',water:'#9dcbd6',art:'mountain'}
function destinationTheme(mode:Mode,code:string) {return (mode==='vietnam'?themes:countryThemes)[code] ?? defaultTheme}
function DestinationArt({theme, artId}: {theme:DestinationTheme;artId:string}) {
  const {sky,land,water,ink,art}=theme
  const pine=(x:number,y:number,scale:number)=> <g transform={'translate('+x+' '+y+') scale('+scale+')'}><path d="M0 1-11 17h6l-12 14h10l-12 15h38L7 31h10L5 17h6Z" fill={land}/><path d="M0 1V48" stroke="#376d59" strokeWidth="1.5" opacity=".5"/></g>
  const temple=(x:number,y:number,scale:number)=> <g transform={'translate('+x+' '+y+') scale('+scale+')'}><rect x="-24" y="24" width="48" height="22" rx="1" fill="#f7ddac"/><path d="M-29 26-17 16H17L29 26Z" fill={ink}/><path d="M-20 15-11 6H11L20 15Z" fill={ink}/><path d="M-15 6 0-1 15 6Z" fill="#a95a3a"/><rect x="-3" y="27" width="6" height="19" fill="#805b44"/><path d="M-16 30v16M16 30v16" stroke="#ae8150" strokeWidth="2"/><path d="M-29 47h58" stroke="#af8b60" strokeWidth="3"/></g>
  return <svg aria-hidden="true" viewBox="0 0 160 96" preserveAspectRatio="xMaxYMid slice" className="absolute inset-y-0 right-0 h-full w-[58%] pointer-events-none">
    <defs><linearGradient id={artId+'-sky'} x1="0" y1="0" x2="0" y2="1"><stop stopColor={sky}/><stop offset="1" stopColor={theme.bg}/></linearGradient><linearGradient id={artId+'-fade'}><stop stopColor="white" stopOpacity="0"/><stop offset=".48" stopColor="white" stopOpacity=".88"/><stop offset="1" stopColor="white"/></linearGradient><mask id={artId+'-mask'}><rect width="160" height="96" fill={'url(#'+artId+'-fade)'}/></mask></defs>
    <g mask={'url(#'+artId+'-mask)'}>
      <rect width="160" height="96" fill={'url(#'+artId+'-sky)'}/>
      <circle cx="127" cy="19" r="12" fill="#fff4c9" opacity=".85"/>
      <path d="M24 26q8-7 17-3 5-10 17-3 10-2 13 5H24M106 32q6-6 13-3 5-7 13-2 7-2 13 5Z" fill="white" opacity=".68"/>
      <path d="M0 67 30 38 47 51 73 25 95 46 121 35 160 52V96H0Z" fill={land} opacity=".26"/>
      <path d="M0 78 33 60 51 69 79 44 100 65 127 47 160 60V96H0Z" fill={land} opacity=".53"/>
      {['bay','karst','beach','boat','cape','port','bridge'].includes(art)&&<><path d="M0 71Q42 65 72 72T160 68V96H0Z" fill={water}/><path d="M42 80h24m14 7h35m-13-10h41m-90 15h21m58-10h22" stroke="white" strokeWidth="1.5" opacity=".55" strokeLinecap="round"/></>}
      {art==='temple'&&<><path d="M30 83Q90 66 160 79V96H30" fill={land}/>{temple(119,20,1.25)}<path d="M73 79h80" stroke="#f2e0ba" strokeWidth="7"/><circle cx="151" cy="55" r="17" fill={land}/><circle cx="79" cy="65" r="12" fill={land}/></>}
      {art==='palace'&&<><path d="M26 82h134v14H26" fill={water}/>{temple(91,35,.85)}{temple(130,20,1.3)}<path d="M49 82h111" stroke="#e8d1ac" strokeWidth="6"/></>}
      {art==='bay'&&<><path d="M63 70 68 40Q77 20 86 34L94 70ZM100 70 105 33Q115 9 125 30L136 70ZM132 70 142 47Q152 37 160 52V70" fill={land}/><path d="M73 63 80 40 87 63M111 58l9-30 8 34" stroke="#d0e9d0" strokeWidth="2" opacity=".5"/><path d="M87 83h57l-7 5H95Z" fill="#fff"/><path d="M112 81V62l-15 17Z" fill="#fff6d9"/><path d="M113 62v20" stroke={ink}/></>}
      {art==='karst'&&<><path d="M64 76 70 47Q81 15 94 40L104 76ZM103 76 116 38Q130 15 141 45L158 76" fill={land}/><path d="M29 90Q80 73 160 80" fill="none" stroke="#c9df87" strokeWidth="9"/><path d="M101 87h34l-6 5h-22Z" fill="#a76a3c"/><path d="M118 82l-8 10" stroke="#785036" strokeWidth="2"/></>}
      {art==='terraces'&&<><path d="M58 96V74Q89 48 117 41T160 26V96Z" fill={land}/>{[0,1,2,3,4].map(i=><path key={i} d={'M'+(59+i*8)+' '+(91-i*8)+'Q112 '+(82-i*11)+' 160 '+(65-i*8)} stroke={i%2?'#d7e8a0':'#f2d46e'} strokeWidth="5" fill="none" strokeLinecap="round"/>)}</>}
      {art==='bridge'&&<><path d="M52 72H160" stroke="#f7f4e8" strokeWidth="7"/><path d="M61 68Q87 22 115 68Q137 36 158 64" fill="none" stroke="#d9a32c" strokeWidth="7" strokeLinecap="round"/><path d="M76 71v16m53-16v16" stroke="#789ca9" strokeWidth="5"/></>}
      {art==='beach'&&<><path d="M54 96Q111 64 160 77V96Z" fill="#f5e3ac"/><path d="M129 77Q119 49 135 28" stroke="#91714c" strokeWidth="5" fill="none"/><path d="M135 28Q113 7 104 30Q119 19 135 28M135 28Q151 5 160 23Q146 17 135 28M135 28Q111 29 113 48Q122 30 135 28M135 28Q158 24 160 45Q150 33 135 28" fill={land}/></>}
      {art==='forest'&&<><path d="M41 96Q90 68 160 78V96Z" fill="#89b4a0"/>{pine(87,39,.9)}{pine(123,19,1.25)}{pine(153,33,1.1)}</>}
      {art==='city'&&<><path d="M43 96V69H160V96" fill={land}/><rect x="141" y="21" width="12" height="53" rx="5" fill="#84b8cb"/><rect x="130" y="39" width="10" height="34" fill="#c6d9df"/><rect x="69" y="53" width="67" height="32" fill="#f6d5a0"/><path d="M64 54 80 43h44l17 11Z" fill="#bb6949"/><rect x="96" y="27" width="15" height="57" fill="#ffdfab"/><path d="M92 29 103 17 115 29Z" fill="#b96c49"/><circle cx="103" cy="38" r="4" fill="#fff7df"/>{[77,87,118,128].map(x=><path key={x} d={'M'+x+' 61v14'} stroke="#b27f54" strokeWidth="4"/>)}<path d="M68 85h72" stroke="#d5b184" strokeWidth="4"/></>}
      {art==='boat'&&<><path d="M78 75h73l-12 13H95Z" fill="#916741"/><path d="M89 62Q117 40 145 62Z" fill="#e3b95c"/><path d="M94 62v13m46-13v13" stroke="#8e714b" strokeWidth="2"/>{[0,1,2,3,4].map(i=><circle key={i} cx={101+i*8} cy="73" r="4" fill={i%2?'#eab65b':'#8ab45d'}/>)}</>}
      {art==='cape'&&<><path d="M52 89Q96 66 160 77V96H52Z" fill={land}/><path d="M125 16 142 75h-35Z" fill="#f9f1df"/><path d="M125 16v59" stroke="#c2aa80" strokeWidth="1.5"/><path d="M125 15v-9l16 5-16 5" fill="#d56a54"/><circle cx="151" cy="73" r="12" fill="#5e9d72"/></>}
      {art==='port'&&<><path d="M68 79h83l-10 11H81Z" fill="#536f93"/><path d="M79 75h41v-10H79m15-10h24v10" fill="#d99b6d"/><path d="M127 75V29l19-13 12 10M127 29h31M151 28v27" stroke="#b65f59" strokeWidth="3" fill="none"/><path d="M127 30 105 58" stroke="#b65f59" strokeWidth="2"/></>}
      {art==='mountain'&&<><path d="M58 86 114 22 159 86Z" fill={land}/><path d="M95 45 114 22 132 45l-10-5-8 6-9-6Z" fill="#fff7f1"/><path d="M36 96Q93 70 160 88V96Z" fill={water}/></>}
    </g>
  </svg>
}
function DestinationCard({mode, code, label, date, selected, onSelect}: {mode:Mode;code:string;label:string;date:string|null;selected:boolean;onSelect:()=>void}) {
  const theme=destinationTheme(mode,code)
  const Icon=theme.icon
  const artId=useId()
  return <button type="button" aria-label={label} aria-pressed={selected} onClick={onSelect} className={cn('relative isolate box-border flex min-h-[86px] min-w-0 items-start gap-2 overflow-hidden rounded-ui-md border border-solid p-3 text-start cursor-pointer transition-[box-shadow,border-color,transform] hover:-translate-y-0.5 hover:shadow-ui-sm focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary motion-reduce:transform-none',selected?'border-primary ring-1 ring-primary':'border-border-subtle')} style={{backgroundColor:theme.bg}}>
    <DestinationArt theme={theme} artId={artId}/>
    <span className="relative grid size-8 shrink-0 place-items-center rounded-ui-sm bg-white/65" style={{color:theme.ink}}><Icon size={18} strokeWidth={1.8} aria-hidden="true"/></span>
    <span className="relative grid min-w-0 flex-1 gap-1 pt-0.5">
      <strong className="wrap-anywhere text-ui-body font-semibold leading-tight text-slate-900">{label}</strong>
      {date&&<span className="flex items-center gap-1 text-ui-caption leading-tight text-slate-700"><CalendarDays size={12} className="shrink-0" aria-hidden="true"/>{date}</span>}
    </span>
  </button>
}


function DestinationTray({children, title, count, mode}: {children:ReactNode;title:string;count:string;mode:Mode}) {
  const rail=useRef<HTMLDivElement>(null)
  const [edges,setEdges]=useState({prev:false,next:false})
  useEffect(()=>{
    const el=rail.current
    if(!el)return
    const update=()=>{const prev=el.scrollLeft>2;const next=el.scrollLeft+el.clientWidth<el.scrollWidth-2;setEdges(old=>old.prev===prev&&old.next===next?old:{prev,next})}
    el.scrollLeft=0
    const observer=typeof ResizeObserver==='undefined'?null:new ResizeObserver(update)
    observer?.observe(el)
    el.addEventListener('scroll',update,{passive:true})
    update()
    return()=>{observer?.disconnect();el.removeEventListener('scroll',update)}
  },[mode,count])
  const move=(direction:number)=>{
    const el=rail.current
    if(!el)return
    const column=el.firstElementChild?.getBoundingClientRect().width??210
    const gap=Number.parseFloat(window.getComputedStyle(el).columnGap)||0
    const step=column+gap
    const columns=Math.max(1,Math.floor((el.clientWidth+gap)/step))
    const reduced=window.matchMedia('(prefers-reduced-motion: reduce)').matches
    el.scrollBy({left:direction*columns*step,behavior:reduced?'auto':'smooth'})
  }
  const t=useUiTranslation()
  return <section className="grid min-w-0 gap-2.5">
    <div className="flex min-w-0 items-center justify-between gap-2">
      <h3 className="m-0 text-ui-subtitle font-semibold text-foreground">{title}</h3>
      <div className="flex shrink-0 items-center gap-1">
        <span className="me-1 text-ui-caption text-muted-foreground tabular-nums">{count}</span>
        {(edges.prev||edges.next)&&<>
          <Button variant="ghost" size="icon" className="size-control-sm rounded-full" disabled={!edges.prev} aria-label={t('profile.travelPreviousPlaces')} onClick={()=>move(-1)}><ChevronLeft size={18}/></Button>
          <Button variant="ghost" size="icon" className="size-control-sm rounded-full" disabled={!edges.next} aria-label={t('profile.travelNextPlaces')} onClick={()=>move(1)}><ChevronRight size={18}/></Button>
        </>}
      </div>
    </div>
    <div ref={rail} dir="ltr" role="group" aria-label={title} className="grid min-w-0 max-w-full grid-flow-col grid-rows-2 auto-cols-[min(76%,230px)] gap-2.5 overflow-x-auto overflow-y-hidden snap-x snap-proximity overscroll-x-contain p-0.5 pb-1.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden [&>button]:snap-start">
      {children}
    </div>
  </section>
}

// Approximate display markers derived from the largest simplified boundary ring.
// These are region representatives, not actual check-in coordinates.
function regionCenter(path: string): [number, number] | null {
  const rings = path.split('M').filter(Boolean).map(r => r.replace(/Z/g, '').split('L').map(p => p.split(',').map(Number)).filter(p => p.length === 2 && p.every(Number.isFinite)))
  let best: [number, number] | null = null
  let largest = 0
  for (const ring of rings) {
    let area = 0, cx = 0, cy = 0
    for (let i = 0; i < ring.length; i++) {
      const [x, y] = ring[i], [nx, ny] = ring[(i + 1) % ring.length]
      const cross = x * ny - nx * y
      area += cross; cx += (x + nx) * cross; cy += (y + ny) * cross
    }
    if (Math.abs(area) > largest) {
      largest = Math.abs(area)
      best = [cx / (3 * area) - 180, 90 - cy / (3 * area)]
    }
  }
  return best && Math.abs(best[0]) <= 180 && Math.abs(best[1]) <= 85 ? best : null
}
type ExplorePoint = { code: string; label: string; date: string; center: [number, number] | null }
function MapSources({external}:{external:boolean}) {
  const t=useUiTranslation()
  return <div className="flex min-w-0 flex-wrap items-center justify-end gap-x-1.5 gap-y-0.5 px-0.5 text-[10px] leading-4 text-muted-foreground">
    {external&&<><a href="https://openfreemap.org/" target="_blank" rel="noreferrer" className="text-inherit no-underline hover:underline">OpenFreeMap</a>
    <span aria-hidden="true">·</span>
    <a href="https://openmaptiles.org/" target="_blank" rel="noreferrer" className="text-inherit no-underline hover:underline">© OpenMapTiles</a>
    <span aria-hidden="true">·</span>
    <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer" className="text-inherit no-underline hover:underline">© OpenStreetMap contributors</a>
    <span aria-hidden="true">·</span></>}
    <details className="relative z-20">
      <summary className="cursor-pointer list-none underline-offset-2 hover:underline [&::-webkit-details-marker]:hidden">{t('profile.travelMapSources')}</summary>
      <div className="absolute bottom-full right-0 mb-1 w-[min(280px,70vw)] rounded-ui-md border border-solid border-border-subtle bg-card p-3 text-ui-caption leading-relaxed text-foreground shadow-ui-md">
        <strong className="mb-1.5 block">{t('profile.travelMapSources')}</strong>
        <p className="m-0">{t('profile.travelMapApproximate')} <a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="underline">GSO / OCHA HDX (CC BY-IGO)</a> · <a href="https://www.naturalearthdata.com/" target="_blank" rel="noreferrer" className="underline">Natural Earth / geo-countries (PDDL)</a>.</p>
      </div>
    </details>
  </div>
}

function ExploreMap({mode, points, selected, onSelect, fallback, compact = false, toolbar, tall=false, overview=false}: {mode: Mode; points: ExplorePoint[]; selected: string | null; onSelect: (code: string) => void; fallback: ReactNode; compact?: boolean; toolbar?: ReactNode; tall?:boolean; overview?:boolean}) {
  const t = useUiTranslation()
  const node = useRef<HTMLDivElement>(null)
  const mapRef = useRef<LibreMap | null>(null)
  const markers = useRef<LibreMarker[]>([])
  const selectRef = useRef(onSelect)
  const [attempt, setAttempt] = useState(0)
  const mapKey = `${mode}:${attempt}:${compact}:${overview}`
  const [load, setLoad] = useState<{ key: string; status: 'loading' | 'ready' | 'failed' }>({ key: mapKey, status: 'loading' })
  if (load.key !== mapKey) setLoad({ key: mapKey, status: 'loading' })
  const ready = load.key === mapKey && load.status === 'ready'
  const failed = load.key === mapKey && load.status === 'failed'
  useEffect(() => { selectRef.current = onSelect }, [onSelect])
  useEffect(() => {
    if(typeof WebGLRenderingContext==='undefined'||typeof ResizeObserver==='undefined')return
    let disposed = false
    let instance: LibreMap | undefined
    let observer: ResizeObserver | undefined
    const timer = window.setTimeout(() => { if (!disposed) setLoad({ key: mapKey, status: 'failed' }) }, 18000)
    void Promise.all([import('maplibre-gl'), import('maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url')]).then(([lib,worker]) => {
      if (disposed || !node.current) return
      lib.setWorkerUrl(worker.default)
      instance = new lib.Map({container: node.current, style:'https://tiles.openfreemap.org/styles/liberty', center: mode === 'vietnam' ? [106.0, 16.0] : [15, 20], zoom: mode === 'vietnam' ? 4.7 : 1.2, attributionControl: false, maxZoom: 13, scrollZoom: false, dragRotate: !compact, pitchWithRotate: !compact})
      mapRef.current = instance
      observer = new ResizeObserver(() => instance?.resize())
      observer.observe(node.current)
      instance.on('load', () => {
        if (disposed || !instance) return
        window.clearTimeout(timer)
        const fillColors = overview
          ? {water:'#179ed5',landcover_wood:'#72b64d',landcover_grass:'#a9d36d',park:'#93c85b'}
          : {water:'#60bce5',landcover_wood:'#91c471',landcover_grass:'#b5d695',park:'#d8e8c8'}
        for (const [layer,color] of Object.entries(fillColors)) {
          if (instance.getLayer(layer)) instance.setPaintProperty(layer,'fill-color',color)
        }
        if (instance.getLayer('background')) instance.setPaintProperty('background','background-color',overview?'#c6e2a0':'#edf2da')
        // Preserve source boundary geometry, classifications and disputed-line patterns.
        if (overview) {
          for (const layer of ['boundary_2','boundary_3','boundary_disputed']) {
            if (instance.getLayer(layer)) instance.setPaintProperty(layer,'line-color','#607c58')
          }
        }
        if (compact && mode==='vietnam') instance.fitBounds([[102,8],[110,24]],{padding:{top:overview?32:62,bottom:overview?15:24,left:22,right:22},duration:0})
        setLoad({ key: mapKey, status: 'ready' })
      })
      instance.on('error', () => { /* Transient tile errors do not immediately discard the map. */ })
    }).catch(() => { if (!disposed) setLoad({ key: mapKey, status: 'failed' }) })
    return () => { disposed = true; window.clearTimeout(timer); observer?.disconnect(); markers.current.forEach(m => m.remove()); markers.current = []; instance?.remove(); mapRef.current = null }
  }, [mapKey, mode, compact, overview])
  const pointKey = JSON.stringify(points)
  useEffect(() => {
    if (!ready || !mapRef.current) return
    let disposed = false
    const instance = mapRef.current
    const list = JSON.parse(pointKey) as ExplorePoint[]
    void import('maplibre-gl').then(lib => {
      if (disposed || mapRef.current !== instance) return
      markers.current = list.flatMap(point => {
        if (!point.center) return []
        const button = document.createElement('button')
        button.type = 'button'
        button.className = cn('grid place-items-center rounded-full border-2 border-solid border-white bg-primary text-primary-foreground shadow-ui-md cursor-pointer font-semibold', compact ? 'size-6 text-[9px]' : 'size-10',point.code===selected && 'ring-2 ring-primary/40')
        button.textContent = '●'
        button.title = point.label
        button.setAttribute('aria-label', point.label)
        button.setAttribute('aria-pressed', String(point.code === selected))
        button.onclick = () => selectRef.current(point.code)
        return [new lib.Marker({element: button}).setLngLat(point.center).addTo(instance)]
      })
    })
    return () => { disposed = true; markers.current.forEach(m => m.remove()); markers.current = [] }
  }, [ready, pointKey, selected, compact])
  useEffect(() => {
    if (!ready || !selected) return
    const point = (JSON.parse(pointKey) as ExplorePoint[]).find(p => p.code === selected)
    if (point?.center) mapRef.current?.easeTo({center:point.center, zoom: compact ? (mode === 'vietnam' ? 5.5 : 2.5) : (mode === 'vietnam' ? 7 : 4), duration:400})
  }, [ready, selected, pointKey, mode, compact])
  return <div className="grid min-w-0 content-start gap-1"><div className="relative min-w-0 overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-muted">
    <div ref={node} className={cn("w-full",!ready||failed?"invisible":"",compact ? (tall ? "h-[420px] lg:h-[540px]" : overview ? "aspect-[2.05] min-h-[260px] max-h-[410px]" : "h-[320px] sm:h-[390px]") : "h-[min(57dvh,540px)] min-h-[300px]")} />

    {(!ready||failed)&&<div className="absolute inset-0 overflow-hidden">{fallback}</div>}{failed&&<div className="absolute bottom-11 start-3 z-10"><Button size="sm" variant="secondary" onClick={()=>setAttempt(v=>v+1)}>{t('common.retry')}</Button></div>}
    {toolbar}
    {ready && !failed && <div className={cn("absolute right-3 grid gap-0.5 rounded-ui-md border border-solid border-border-subtle bg-card p-1 shadow-ui-sm",compact ? "bottom-3" : "top-3")}>
      <Button size="icon" variant="ghost" className="cursor-pointer hover:text-primary" aria-label={t('discover.zoomIn')} onClick={()=>mapRef.current?.zoomIn()}><Plus size={18}/></Button>
      <Button size="icon" variant="ghost" className="cursor-pointer hover:text-primary" aria-label={t('discover.zoomOut')} onClick={()=>mapRef.current?.zoomOut()}><Minus size={18}/></Button>
      <Button size="icon" variant="ghost" aria-label={t('profile.footprint')} onClick={()=>{if(compact&&mode==='vietnam')mapRef.current?.fitBounds([[102,8],[110,24]],{padding:{top:overview?32:62,bottom:overview?15:24,left:22,right:22},duration:350});else mapRef.current?.easeTo({center:mode==='vietnam'?[106,16]:[15,20],zoom:mode==='vietnam'?4.7:1.2})}}><LocateFixed size={18}/></Button>
    </div>}
  </div><MapSources external={ready&&!failed}/></div>
}

export default function ProfileRegionMap({ data, catalog, layout }: { data: TravelPassport; catalog: TravelCatalog | null; layout?: 'overview'|'places' }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [mode, setMode] = useState<Mode>(() => data.provinces != null ? 'vietnam' : 'world')
  const [selected, setSelected] = useState<string | null>(null)
  const [zoom, setZoom] = useState(1)
  const [exploreTab, setExploreTab] = useState<'map' | 'timeline' | 'trips'>('map')
  const active = mode === 'vietnam' && data.provinces == null ? 'world' : mode === 'world' && data.countries == null ? 'vietnam' : mode
  const visits = active === 'vietnam' ? data.provinces : data.countries
  const matchingVersion = data.geographyVersion === boundaries.version && data.catalogVersion === boundaries.catalogVersion
  const names = new Map(catalog?.provinces.map(p => [p.code, p.name]))
  const regionNames = new Intl.DisplayNames([locale], { type: 'region', fallback: 'code' })
  const label = (code: string) => active === 'vietnam' ? names.get(code) ?? code : /^[A-Z]{2}$/.test(code) ? regionNames.of(code) ?? code : code
  const visited = new Set(visits?.map(item => item.code))
  const selectedVisit = visits?.find(item => item.code === selected)
  const selectedDate = selectedVisit ? new Date(selectedVisit.firstVisitedAt) : null
  const date = selectedDate && !Number.isNaN(selectedDate.getTime()) ? formatUiDate(selectedDate, locale, { dateStyle: 'medium', timeZone: 'UTC' }) : null
  if (visits == null) return <p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t('profile.travelMapUnavailable')}</p>

  const modes = <div className="inline-grid box-border grid-cols-2 items-stretch gap-0.5 rounded-full border border-solid border-border-subtle bg-card p-[3px] shadow-ui-sm" role="group" aria-label={t('profile.footprint')}>
    {(['vietnam', 'world'] as const).map(item => <button type="button" key={item} className={cn('box-border inline-flex h-7 min-w-0 items-center justify-center whitespace-nowrap rounded-full border-0 px-3 py-0 text-[12px] font-semibold leading-none transition-colors cursor-pointer focus-visible:outline-2 focus-visible:outline-primary disabled:cursor-not-allowed disabled:opacity-50',active === item ? 'bg-primary text-primary-foreground' : 'bg-transparent text-muted-foreground hover:bg-muted hover:text-foreground')} aria-pressed={active === item} disabled={(item === 'vietnam' ? data.provinces : data.countries) == null} onClick={() => { setMode(item); setSelected(null); setZoom(1) }}>{t(item === 'vietnam' ? 'profile.travelMapVietnam' : 'profile.travelMapWorld')}</button>)}
  </div>
  const box = (active === 'vietnam' ? boundaries.vietnamViewBox : '0 0 360 180').split(' ').map(Number)
  const [x, y, w, h] = box
  const view = [x + w / 2 - w / (2 * zoom), y + h / 2 - h / (2 * zoom), w / zoom, h / zoom].join(' ')
  const map = (expanded: boolean, controls?: ReactNode, hideControls = false) => <div className="relative isolate h-full overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-[#dceef4]">
    <div className="absolute inset-0 pointer-events-none bg-[radial-gradient(ellipse_at_center,#eaf8f8,transparent_78%)]" aria-hidden="true" />
    <svg role="img" aria-label={t('profile.footprint')} viewBox={view} className={cn('relative box-border block w-full px-8 py-14 sm:px-12', expanded ? 'h-[min(57dvh,540px)] min-h-[300px]' : layout==='overview' ? 'h-full min-h-[260px] py-8' : layout==='places' ? 'h-[420px] lg:h-[540px]' : active === 'vietnam' ? 'h-[390px] sm:h-[440px]' : 'h-[270px] sm:h-[360px]')}>
      {boundaries[active].map(({ code, path }) => <path key={code} d={path} fillRule="evenodd" vectorEffect="non-scaling-stroke" data-geography-code={code} data-visited={visited.has(code) ? 'true' : 'false'} className={cn('stroke-card stroke-1', visited.has(code) ? 'cursor-pointer fill-[#168c79] hover:fill-[#0e7363]' : 'fill-[#c7dfbe] hover:fill-[#afd0a4]', selected === code && visited.has(code) && 'stroke-foreground stroke-2')} onClick={visited.has(code) ? () => setSelected(code) : undefined}>
        <title>{label(code)}</title>
      </path>)}
    </svg>
    {!hideControls && <div className="absolute top-3 left-3">{modes}</div>}
    {controls && <div className="absolute top-3 right-3">{controls}</div>}
    <div className="absolute right-3 bottom-12 grid gap-1 rounded-ui-md border border-solid border-border-subtle bg-card p-ui-1 shadow-ui-sm">
      <Button variant="ghost" size="icon" className="size-control-touch" aria-label={t('discover.zoomIn')} disabled={zoom >= 4} onClick={() => setZoom(z => Math.min(4, z * 1.4))}><Plus className="size-icon-md" /></Button>
      <Button variant="ghost" size="icon" className="size-control-touch" aria-label={t('discover.zoomOut')} disabled={zoom === 1} onClick={() => setZoom(z => Math.max(1, z / 1.4))}><Minus className="size-icon-md" /></Button>
    </div>
    <div className="absolute left-3 bottom-3 right-3">{legend}</div>
  </div>
  const legend = <div className="flex flex-wrap items-center gap-x-ui-4 gap-y-ui-2 text-ui-label text-muted-foreground">
    <span className="inline-flex items-center gap-ui-2"><span className="size-2.5 rounded-full bg-[#168c79]" aria-hidden="true" />{t('profile.travelMapVisited')}</span>
    <span className="inline-flex items-center gap-ui-2"><span className="size-2.5 rounded-full bg-[#c7dfbe]" aria-hidden="true" />{t('profile.travelMapNotRecorded')}</span>
  </div>
  const visitDetails = <>
    {layout==='places'&&visits.length>0?<div className="grid content-start gap-3"><h3 className="m-0 text-ui-subtitle font-semibold">{t(active==='vietnam'?'profile.visitedProvinces':'profile.visitedCountries')} · {formatUiNumber(visits.length,locale)}</h3><div className="grid content-start gap-2 lg:max-h-[480px] lg:overflow-y-auto">{visits.map(item=>{const d=new Date(item.firstVisitedAt);return <DestinationCard key={item.code} mode={active} code={item.code} label={label(item.code)} date={Number.isNaN(d.getTime())?null:formatUiDate(d,locale,{dateStyle:'medium',timeZone:'UTC'})} selected={selected===item.code} onSelect={()=>setSelected(item.code)}/>})}</div></div>:layout!=='overview'&&visits.length > 0 && <DestinationTray mode={active} title={t(active==='vietnam'?'profile.visitedProvinces':'profile.visitedCountries')} count={formatUiNumber(visits.length,locale)}>
      {visits.map(item => {const d=new Date(item.firstVisitedAt); const month=Number.isNaN(d.getTime())?null:new Intl.DateTimeFormat(locale,{month:'2-digit',year:'numeric',timeZone:'UTC'}).format(d);return <DestinationCard key={item.code} mode={active} code={item.code} label={label(item.code)} date={month} selected={selected===item.code} onSelect={()=>setSelected(item.code)}/>})}
    </DestinationTray>}
    {selectedVisit && <p role="status" className="m-0 rounded-ui-md bg-accent p-ui-3 text-ui-body"><strong>{label(selectedVisit.code)}</strong>{date && <> · {t('profile.travelFirstRecorded', { date })}</>}</p>}
  </>

  if (!matchingVersion) return <div className="grid gap-ui-3"><p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t('profile.travelMapUnavailable')}</p>{visitDetails}</div>
  const progress = active === 'vietnam' && data.provincesTotal != null && data.provincesTotal > 0 && <div className="grid gap-ui-2"><div className="flex flex-wrap justify-between gap-ui-2 text-ui-label"><span>{t('profile.visitedProvinces')}</span><strong className="tabular-nums">{formatUiNumber(visits.length, locale)}/{formatUiNumber(data.provincesTotal, locale)}</strong></div><progress aria-label={t('profile.visitedProvinces')} value={visits.length} max={data.provincesTotal} className="h-1.5 w-full appearance-none overflow-hidden rounded-full border-0 bg-muted [&::-webkit-progress-bar]:bg-muted [&::-webkit-progress-value]:bg-primary [&::-webkit-progress-value]:rounded-full [&::-moz-progress-bar]:bg-primary" /></div>
  const points: ExplorePoint[] = visits.map(v => ({code:v.code, label:label(v.code), date:v.firstVisitedAt, center:regionCenter(boundaries[active].find(b=>b.code===v.code)?.path ?? '')}))
  const sorted = [...points].sort((a,b)=>b.date.localeCompare(a.date))
  const formattedDate = (value:string) => { const d=new Date(value); return Number.isNaN(d.getTime()) ? value : formatUiDate(d, locale, {dateStyle:'medium',timeZone:'UTC'}) }
  return <figure className={cn("m-0 grid min-w-0 gap-ui-4",layout==="places"&&"lg:grid-cols-[minmax(0,1.2fr)_minmax(280px,1fr)]")}>
    <Dialog>
      <ExploreMap compact overview={layout==='overview'} tall={layout==='places'} mode={active} points={points} selected={selected} onSelect={setSelected} fallback={map(false, undefined, true)} toolbar={<><div className="absolute top-3 left-3">{modes}</div><div className="absolute top-3 right-3"><DialogTrigger asChild><Button variant="ghost" size="icon" className="size-control-touch rounded-ui-md border border-solid border-border-subtle bg-card text-foreground shadow-ui-sm cursor-pointer hover:bg-accent" aria-label={t('common.ui.previewNamed', { v1: t('profile.footprint') })}><Maximize2 aria-hidden="true" className="size-icon-md" /></Button></DialogTrigger></div></>}/>
        <DialogContent className="w-[min(96vw,1120px)] max-w-none max-h-[94dvh] overflow-y-auto" aria-describedby={undefined}>
          <DialogTitle className="m-0 pe-10">{t('profile.footprint')}</DialogTitle>
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex flex-wrap items-center gap-1" role="group" aria-label={t('profile.travelJourney')}>
              {([{key:'map',title:'profile.footprint',Icon:MapIcon},{key:'timeline',title:'profile.timeline',Icon:Route},{key:'trips',title:'profile.featuredTrips',Icon:CalendarDays}] as const).map(({key,title,Icon})=><Button key={key} size="sm" variant="ghost" className={cn('min-h-control-touch',exploreTab===key&&'bg-accent text-primary')} aria-pressed={exploreTab===key} onClick={()=>setExploreTab(key)}><Icon className="size-icon-sm"/>{t(title)}</Button>)}
            </div>
            {modes}
          </div>
          {exploreTab==='map' && <div className="grid min-w-0 gap-4 md:grid-cols-[minmax(0,1.8fr)_minmax(235px,1fr)]">
            <ExploreMap mode={active} points={points} selected={selected} onSelect={setSelected} fallback={map(true, undefined, true)}/>
            <aside className="grid content-start min-w-0 gap-3">
              <div className="flex items-center justify-between gap-2"><h3 className="m-0 text-ui-subtitle font-semibold">{t('profile.travelPlaces')}</h3><span className="text-ui-caption text-muted-foreground">{formatUiNumber(points.length,locale)}</span></div>
              <div className="grid gap-1 max-h-64 overflow-y-auto">
                {points.map(p=><button key={p.code} type="button" aria-label={p.label} className={cn('flex min-h-control-touch items-center gap-3 rounded-ui-md border-0 bg-card p-2 text-start text-foreground cursor-pointer hover:bg-muted',selected===p.code&&'bg-accent')} aria-pressed={selected===p.code} onClick={()=>setSelected(p.code)}><span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-accent text-primary"><MapPin size={19}/></span><span className="grid min-w-0 flex-1 gap-1"><strong className="wrap-anywhere text-ui-body">{p.label}</strong><span className="text-ui-caption text-muted-foreground">{formattedDate(p.date)}</span></span><ChevronRight className="size-icon-sm text-muted-foreground"/></button>)}
                {!points.length&&<p className="m-0 text-ui-label text-muted-foreground">{t('profile.travelEmpty')}</p>}
              </div>
              {selectedVisit&&<div className="grid gap-2 rounded-ui-lg bg-surface-input p-3"><strong className="text-ui-subtitle">{label(selectedVisit.code)}</strong>{date&&<span className="text-ui-caption text-muted-foreground">{t('profile.travelFirstRecorded',{date})}</span>}</div>}
              {progress}
            </aside>
          </div>}
          {exploreTab==='timeline'&&<div className="grid gap-3 min-h-40">{sorted.map(p=><div key={p.code} className="flex items-start gap-3 border-b border-solid border-border-subtle border-x-0 border-t-0 pb-3"><span className="grid size-10 shrink-0 place-items-center rounded-full bg-accent text-primary"><MapPin size={18}/></span><div className="grid flex-1 gap-1"><span className="text-ui-caption text-muted-foreground">{formattedDate(p.date)}</span><strong>{p.label}</strong></div><Button size="sm" variant="ghost" onClick={()=>{setSelected(p.code);setExploreTab('map')}}><MapIcon className="size-icon-sm"/>{t('profile.footprint')}</Button></div>)}{!sorted.length&&<p>{t('profile.travelEmpty')}</p>}</div>}
          {exploreTab==='trips'&&<div className="grid gap-3 min-h-40">{data.trips?.map(trip=><div key={trip.id} className="flex items-center gap-3 rounded-ui-md border border-solid border-border-subtle p-3"><span className="grid size-10 place-items-center rounded-ui-md bg-accent text-primary"><Route size={18}/></span><div className="grid gap-1 min-w-0"><strong className="wrap-anywhere">{trip.title}</strong><span className="text-ui-label text-muted-foreground">{trip.destination}</span><span className="text-ui-caption text-muted-foreground">{formattedDate(trip.startDate)} – {formattedDate(trip.endDate)}</span></div></div>)}{!data.trips?.length&&<p className="m-0 text-ui-body text-muted-foreground">{t(data.trips===null?'profile.tripsUnavailable':'profile.noTrips')}</p>}</div>}
        </DialogContent>
    </Dialog>
    {(layout!=='overview'||selectedVisit)&&<div className={cn('grid content-start gap-3',layout==='places'&&'lg:col-start-2 lg:row-start-1')}>{layout!=='overview'&&progress}{visitDetails}</div>}
  </figure>
}