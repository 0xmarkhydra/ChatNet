import React, {useState, useRef} from 'react'
import {createRoot} from 'react-dom/client'
import {MapPin, Globe2, Maximize2, Minus, Plus, RotateCcw, X, ChevronDown, Check, ArrowUpRight, Compass} from 'lucide-react'
import {Button} from '@/shared/ui/button'
import {cn} from '@/shared/lib/utils'
import '../src/styles/soco-theme.css'
import '../src/styles/tailwind.css'
import raw from 'virtual:footprint-data'

type Mode='vietnam'|'world'
type Region={code:string;path:string}
const geo=raw as {vietnamViewBox:string;vietnam:Region[];world:Region[]}
const visit={vietnam:'01',world:'VN'}
const place={vietnam:'Hà Nội',world:'Việt Nam'}
const labels = new Intl.DisplayNames(['vi'],{type:'region',fallback:'code'})
const svgBox=(mode:Mode)=>mode==='vietnam'?geo.vietnamViewBox.split(' ').map(Number):[0,0,360,180]
function App(){
 const [mode,setMode]=useState<Mode>('vietnam')
 const [selected,setSelected]=useState(false)
 const [zoom,setZoom]=useState(1)
 const [offset,setOffset]=useState([0,0])
 const [sources,setSources]=useState(false)
 const dialog=useRef<HTMLDialogElement>(null)
 const drag=useRef<{x:number;y:number;ox:number;oy:number;moved:boolean}|null>(null)
 const [x,y,w,h]=svgBox(mode)
 const view=[x+w/2-w/(2*zoom)+offset[0],y+h/2-h/(2*zoom)+offset[1],w/zoom,h/zoom].join(' ')
 const reset=()=>{setZoom(1);setOffset([0,0])}
 const change=(m:Mode)=>{setMode(m);setSelected(false);reset()}
 const attribution=<><span>Ranh giới minh họa, không xác định chủ quyền. </span><a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="text-inherit underline">GSO / OCHA HDX (CC BY-IGO)</a> · <a href="https://www.naturalearthdata.com/" target="_blank" rel="noreferrer" className="text-inherit underline">Natural Earth / geo-countries (PDDL)</a>.</>
 const map=(expanded=false)=><div className={cn('relative isolate box-border overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-surface-input',expanded?'h-[min(65dvh,640px)] min-h-[290px]':'h-[390px] sm:h-[440px]')}>
   <div className="absolute inset-0 pointer-events-none bg-[radial-gradient(ellipse_at_center,white,transparent_75%)]"/>
   <svg aria-label="Bản đồ dấu chân" role="img" viewBox={view} className={cn('absolute box-border inset-0 size-full p-10 sm:p-12',zoom>1?'cursor-grab active:cursor-grabbing touch-none':'touch-pan-y')} onPointerDown={e=>{if(zoom>1)drag.current={x:e.clientX,y:e.clientY,ox:offset[0],oy:offset[1],moved:false}}} onPointerMove={e=>{if(!drag.current)return;const d=drag.current;const dx=e.clientX-d.x,dy=e.clientY-d.y;if(Math.abs(dx)+Math.abs(dy)>4)d.moved=true;if(d.moved){const r=e.currentTarget.getBoundingClientRect();const scale=Math.max(w/zoom/r.width,h/zoom/r.height);setOffset([d.ox-dx*scale,d.oy-dy*scale])}}} onPointerUp={()=>{drag.current=null}} onPointerLeave={()=>{drag.current=null}}>
    {geo[mode].map(r=><path key={r.code} d={r.path} data-geography-code={r.code} fillRule="evenodd" vectorEffect="non-scaling-stroke" className={cn('stroke-white stroke-[0.85] transition-colors',r.code===visit[mode]?'fill-primary cursor-pointer hover:fill-primary/80':'fill-muted-foreground/25 hover:fill-muted-foreground/40')} onClick={r.code===visit[mode]?()=>setSelected(true):undefined}><title>{r.code===visit[mode]?place[mode]:mode==='world'&&/^[A-Z]{2}$/.test(r.code)?labels.of(r.code):r.code}</title></path>)}
   </svg>
   <div className="absolute top-3 left-3 flex items-center gap-0.5 rounded-ui-md bg-card p-1 shadow-ui-sm border border-solid border-border-subtle">
    {(['vietnam','world'] as const).map(m=><Button key={m} variant={mode===m?'secondary':'ghost'} size="sm" className={cn('h-control-sm min-h-10 px-3 text-ui-label cursor-pointer',mode===m?'text-primary bg-accent':'text-muted-foreground')} aria-pressed={mode===m} onClick={()=>change(m)}>{m==='vietnam'?'Việt Nam':'Thế giới'}</Button>)}
   </div>
   {!expanded&&<Button aria-label="Mở rộng bản đồ" title="Mở rộng" variant="ghost" size="icon" className="absolute right-3 top-3 bg-card shadow-ui-sm border border-solid border-border-subtle size-control-touch cursor-pointer" onClick={()=>dialog.current?.showModal()}><Maximize2 size={18}/></Button>}
   <div className="absolute right-3 bottom-12 flex flex-col gap-1 rounded-ui-md bg-card p-1 shadow-ui-sm border border-solid border-border-subtle">
    <Button variant="ghost" size="icon" className="size-control-touch cursor-pointer" aria-label="Phóng to" disabled={zoom>=4} onClick={()=>setZoom(z=>Math.min(4,z*1.4))}><Plus size={19}/></Button>
    <Button variant="ghost" size="icon" className="size-control-touch cursor-pointer" aria-label="Thu nhỏ" disabled={zoom===1} onClick={()=>{setZoom(z=>Math.max(1,z/1.4));setOffset([0,0])}}><Minus size={19}/></Button>
    {zoom>1&&<Button variant="ghost" size="icon" className="size-control-touch cursor-pointer" aria-label="Đặt lại bản đồ" onClick={reset}><RotateCcw size={17}/></Button>}
   </div>
   {mode==='vietnam'&&<div className="absolute bottom-13 left-4 hidden sm:grid gap-1 text-ui-caption text-muted-foreground"><Compass size={20} strokeWidth={1.5}/><span>1 / {geo.vietnam.length} tỉnh thành</span></div>}
   <div className="absolute bottom-3 left-4 flex flex-wrap items-center gap-x-4 gap-y-1 text-ui-caption text-muted-foreground"><span className="inline-flex items-center gap-1.5"><i className="size-2 rounded-full bg-primary"/>Đã đến</span><span className="inline-flex items-center gap-1.5"><i className="size-2 rounded-full bg-muted-foreground/25"/>Chưa ghi nhận</span></div>
  </div>
 const details=<div className="flex flex-col gap-3">
  <div className="flex items-center justify-between gap-2">
    <h2 className="m-0 text-ui-body font-semibold">Địa điểm đã đến</h2>
    <span className="text-ui-caption text-muted-foreground">1 địa điểm</span>
  </div>
  <button type="button" aria-expanded={selected} onClick={()=>setSelected(s=>!s)} className={cn('box-border flex w-full items-center gap-3 rounded-ui-md border border-solid border-border-subtle bg-card px-3 py-3 cursor-pointer text-left hover:bg-surface-input transition-colors',selected&&'bg-surface-input')}>
   <span className="grid size-10 shrink-0 place-items-center rounded-ui-md bg-accent text-primary"><MapPin size={19} strokeWidth={1.8}/></span>
   <span className="grid flex-1 gap-1"><strong className="text-ui-body text-foreground">{place[mode]}</strong><span className="text-ui-caption text-muted-foreground">Đã ghi nhận · 01/12/2026</span></span>
   <Check size={16} className="text-primary"/><ChevronDown size={16} className={cn('text-muted-foreground transition-transform',selected&&'rotate-180')}/>
  </button>
  {selected&&<div className="rounded-ui-md bg-surface-input px-4 py-3 text-ui-body"><p className="m-0 font-semibold">Kỷ niệm tại {place[mode]}</p><p className="m-0 mt-1 text-ui-label text-muted-foreground">Chưa có nội dung kỷ niệm để hiển thị.</p></div>}
 </div>
 return <main className="min-h-screen box-border bg-background px-3 py-8 sm:px-6 sm:py-12 text-foreground font-sans">
  <div className="mx-auto max-w-[820px] grid gap-3">
   <div className="flex items-center justify-between gap-3 px-1"><span className="text-ui-label font-semibold text-muted-foreground">Hồ sơ <span className="px-1 opacity-50">/</span> Hành trình</span><span className="text-ui-caption text-muted-foreground">Demo V3 · Dữ liệu mẫu</span></div>
   <section className="box-border grid gap-5 rounded-ui-xl border border-solid border-border-subtle bg-card p-4 sm:p-6">
    <header className="flex flex-wrap items-center justify-between gap-4">
     <div className="grid gap-1"><h1 className="m-0 text-ui-page leading-tight font-bold tracking-tight">Bản đồ dấu chân</h1><p className="m-0 text-ui-label text-muted-foreground">Những nơi tôi đã đi qua</p></div>
     <div className="flex items-center gap-5"><div className="flex items-center gap-2"><MapPin size={20} className="text-muted-foreground" strokeWidth={1.6}/><div className="grid"><strong className="text-ui-display leading-none font-bold tabular-nums">1</strong><span className="mt-1 text-ui-caption text-muted-foreground">Tỉnh thành</span></div></div><div className="h-8 w-px bg-border-subtle"/><div className="flex items-center gap-2"><Globe2 size={20} className="text-muted-foreground" strokeWidth={1.6}/><div className="grid"><strong className="text-ui-display leading-none font-bold tabular-nums">1</strong><span className="mt-1 text-ui-caption text-muted-foreground">Quốc gia</span></div></div></div>
    </header>
    {map()}
    {mode==='vietnam'&&<div className="grid gap-2"><div className="flex items-center justify-between text-ui-label"><span className="font-medium">Khám phá Việt Nam</span><span className="text-muted-foreground"><strong className="text-foreground font-semibold">1/{geo.vietnam.length}</strong> · {new Intl.NumberFormat('vi',{style:'percent',maximumFractionDigits:1}).format(1/geo.vietnam.length)}</span></div><progress aria-label="Tiến độ khám phá Việt Nam" value={1} max={geo.vietnam.length} className="h-1.5 w-full overflow-hidden rounded-full bg-muted appearance-none border-0 [&::-webkit-progress-bar]:bg-muted [&::-webkit-progress-value]:bg-primary [&::-webkit-progress-value]:rounded-full [&::-moz-progress-bar]:bg-primary"/></div>}
    {details}
    <div className="border-t border-x-0 border-b-0 border-solid border-border-subtle pt-2"><button className="inline-flex min-h-10 items-center gap-1.5 border-0 bg-transparent p-0 text-ui-caption text-muted-foreground cursor-pointer" onClick={()=>setSources(v=>!v)} aria-expanded={sources}>Nguồn dữ liệu bản đồ <ChevronDown size={13} className={cn(sources&&'rotate-180')}/></button>{sources&&<p className="m-0 text-ui-caption text-muted-foreground leading-relaxed">{attribution}</p>}</div>
   </section>
  </div>
  <dialog ref={dialog} aria-label="Bản đồ mở rộng" className="box-border w-[min(94vw,960px)] max-h-[94dvh] overflow-auto rounded-ui-xl border border-solid border-border-subtle bg-card p-4 sm:p-6 text-foreground shadow-ui-overlay backdrop:bg-black/40">
   <div className="mb-4 flex items-center justify-between"><h2 className="m-0 text-ui-section">Bản đồ dấu chân</h2><Button variant="ghost" size="icon" aria-label="Đóng" onClick={()=>dialog.current?.close()}><X size={20}/></Button></div>{map(true)}<div className="mt-4">{details}</div><p className="text-ui-caption text-muted-foreground">{attribution}</p>
  </dialog>
 </main>
}
createRoot(document.getElementById('root')!).render(<App/>)
