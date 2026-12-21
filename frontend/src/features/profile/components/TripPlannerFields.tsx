import { lazy, Suspense, useEffect, useId, useRef, useState } from 'react'
import { Check, MapPin, Plus, Users, X } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { SearchField } from '@/shared/ui/search-field'
import { PlaceSearchResults } from '@/shared/ui/place-search-results'
import UserAvatar from '@/shared/ui/UserAvatar'
import { requestPlaces, type Place } from '@/shared/api/places'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import type { TripStage } from '../api/travelResources'
const MapPicker = lazy(() => import('@/shared/ui/PostMapPicker'))

export function TripPlaceSearch({ request, value, onSelect, disabled, selectedLabel }: {
  request: ProfileRequest; value: string | null; selectedLabel?: string; onSelect: (place: Place | null) => void; disabled: boolean
}) {
  const t = useUiTranslation(), api = useLatest(request), id = useId()
  const [query,setQuery]=useState(''), [open,setOpen]=useState(false), [active,setActive]=useState(-1)
  const [result,setResult]=useState<{query:string;places:Place[];error:boolean}|null>(null)
  const [last,setLast]=useState<Place|null>(null), [revision,setRevision]=useState(0)
  const root=useRef<HTMLDivElement>(null)
  const term=query.trim(), expanded=open&&!disabled
  const current=result?.query===term?result:null
  const places=current?.places??[]
  const label=selectedLabel||(last?.id===value?last?.name:value)||''
  useEffect(()=>{
    if(!expanded)return
    const abort=new AbortController()
    const timer=setTimeout(()=>{
      void requestPlaces(api.current,term,abort.signal,30).then(places=>{
        if(!abort.signal.aborted)setResult({query:term,places,error:false})
      }).catch(()=>{if(!abort.signal.aborted)setResult({query:term,places:[],error:true})})
    },300)
    return()=>{clearTimeout(timer);abort.abort()}
  },[api,term,expanded,revision])
  useEffect(()=>{
    if(!expanded)return
    const outside=(e:PointerEvent)=>{if(e.target instanceof Node&&!root.current?.contains(e.target)){setOpen(false);setQuery('');setActive(-1)}}
    document.addEventListener('pointerdown',outside)
    return()=>document.removeEventListener('pointerdown',outside)
  },[expanded])
  function close(){setOpen(false);setQuery('');setActive(-1)}
  function show(){if(!open&&!disabled){setResult(null);setOpen(true);setActive(-1)}}
  function choose(p:Place){setLast(p);onSelect(p);close()}
  return <div ref={root} className="relative min-w-0" onBlur={e=>{if(e.relatedTarget&&!e.currentTarget.contains(e.relatedTarget))close()}}>
    <SearchField role="combobox" aria-autocomplete="list" aria-label={t('feed.mapSearch')} placeholder={t('feed.mapSearch')}
      aria-expanded={expanded} aria-controls={expanded?id:undefined} aria-activedescendant={expanded&&places[active]?id+'-'+active:undefined}
      autoComplete="off" disabled={disabled} value={expanded?query:label} onFocus={show} onClick={show}
      onValueChange={next=>{
        if(!expanded&&!next&&value){setLast(null);onSelect(null);close();return}
        setActive(-1);setQuery(next);setOpen(true);if(next.trim()!==term)setResult(null)
      }}
      onKeyDown={e=>{
        if(e.nativeEvent.isComposing)return
        if(e.key==='Escape'&&expanded){e.preventDefault();e.stopPropagation();close()}
        if(e.key==='Enter'&&expanded){e.preventDefault();if(places[active])choose(places[active])}
        if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();if(!expanded){show();return}if(!places.length)return
          const next=e.key==='ArrowDown'?(active+1)%places.length:active<=0?places.length-1:active-1
          setActive(next);document.getElementById(id+'-'+next)?.scrollIntoView?.({block:'nearest'})
        }
      }}/>
    {expanded&&<PlaceSearchResults id={id} label={t('feed.mapSearch')} active={active}
      items={places.map(p=>({key:p.id,name:p.name,description:p.province,selected:p.id===value||(last?.id===p.id&&last.name===value)}))}
      onSelect={index=>choose(places[index])} loading={!current}
      message={current?.error?<Button type="button" variant="ghost" className="w-full" onClick={()=>{setResult(null);setRevision(n=>n+1)}}>{t('common.retry')}</Button>
        :!places.length?<p role="status" className="m-0 p-3 text-center text-ui-caption text-muted-foreground">{t('common.noResults')}</p>:null}/>}
  </div>
}

export function TripDestinationPicker({ request, value, disabled, onChange }: {
  request: ProfileRequest; value: string; disabled: boolean; onChange: (name: string) => void
}) {
  const t=useUiTranslation()
  const [map, setMap]=useState(false)
  const [selected, setSelected]=useState<Place|null>(null)
  return <div className="grid min-w-0 gap-2">
    <strong className="text-ui-label">{t('profile.tripDestination')}</strong>
    <TripPlaceSearch request={request} value={value || null} selectedLabel={selected?.name || value} disabled={disabled} onSelect={place=>{setSelected(place);onChange(place?.name ?? '')}}/>
    <Button type="button" variant="outline" disabled={disabled} onClick={()=>setMap(v=>!v)}><MapPin size={18}/>{t('profile.previewMap')}</Button>
    {map && <Suspense fallback={<p role="status">{t('common.loading')}</p>}><MapPicker verifiedOnly value="" disabled={disabled}
      onConfirm={pin=>{setSelected(null);onChange(pin.name);setMap(false)}}/></Suspense>}
  </div>
}

type Friend = { id: number; username: string; displayName: string }
export function TripFriendPicker({ request, selected, onChange, disabled, excluded = [] }: {
  request: ProfileRequest; selected: string[]; onChange: (names: string[])=>void; disabled: boolean; excluded?: string[]
}) {
  const t=useUiTranslation(), api=useLatest(request)
  const [open,setOpen]=useState(false), [query,setQuery]=useState(''), [retry,setRetry]=useState(0)
  const [friends,setFriends]=useState<Friend[]|null>(null), [error,setError]=useState(false)
  useEffect(()=>{
    if(!open)return
    const abort=new AbortController()
    void api.current('/api/friends',{signal:abort.signal,cache:'no-store'}).then(async response=>{
      if(!response.ok)throw Error('friends unavailable')
      const raw:unknown=await response.json()
      if(!Array.isArray(raw))throw Error('invalid friends')
      const rows=raw.filter(f=>f && f.status==='accepted' && !f.blockedByMe && !f.blockedByOther && typeof f.username==='string' && typeof f.displayName==='string' && Number.isSafeInteger(f.id)) as Friend[]
      if(!abort.signal.aborted){setFriends(rows);setError(false)}
    }).catch(()=>{if(!abort.signal.aborted)setError(true)})
    return ()=>abort.abort()
  },[api,open,retry])
  const needle=query.trim().toLocaleLowerCase()
  const visible=friends?.filter(f=>!excluded.includes(f.username)&&(!needle||(f.username+' '+f.displayName).toLocaleLowerCase().includes(needle)))??[]
  return <div className="grid min-w-0 gap-2">
    <div className="flex flex-wrap items-center justify-between gap-2"><strong className="flex items-center gap-2"><Users size={18}/>{t('profile.travelMembers')}</strong><Button type="button" variant="outline" disabled={disabled} onClick={()=>setOpen(v=>!v)}><Plus size={16}/>{t('profile.travelInvite')}</Button></div>
    {selected.length>0&&<div className="flex flex-wrap gap-2">{selected.map(name=><span key={name} className="flex items-center gap-1 rounded-full bg-accent px-2 py-1 text-ui-caption"><UserAvatar username={name} name={name} className="size-6"/>{name}<button type="button" disabled={disabled} aria-label={t('common.clear')+' '+name} onClick={()=>onChange(selected.filter(n=>n!==name))}><X size={14}/></button></span>)}</div>}
    {open&&<div className="grid gap-2 rounded-ui-md border border-border-subtle p-2">
      <Input type="search" aria-label={t('common.ui.searchNameAccount')} placeholder={t('common.ui.searchNameAccount')} value={query} onChange={e=>setQuery(e.target.value)} disabled={disabled}/>
      {error?<Button type="button" variant="outline" onClick={()=>{setError(false);setRetry(n=>n+1)}}>{t('common.retry')}</Button>:friends===null?<p role="status">{t('common.loading')}</p>:visible.length===0?<p className="text-ui-caption text-muted-foreground">{t('common.noResults')}</p>:<div className="grid max-h-56 gap-1 overflow-y-auto">{visible.map(f=><label key={f.id} className="flex cursor-pointer items-center gap-2 rounded-ui-md p-2 hover:bg-accent"><UserAvatar username={f.username} name={f.displayName||f.username} className="size-9"/><span className="grid min-w-0 flex-1"><strong className="truncate">{f.displayName||f.username}</strong><small className="truncate text-muted-foreground">@{f.username}</small></span><input type="checkbox" checked={selected.includes(f.username)} disabled={disabled} onChange={e=>onChange(e.target.checked?[...selected,f.username]:selected.filter(n=>n!==f.username))}/></label>)}</div>}
    </div>}
  </div>
}

export function plannerDays(start: string, end: string) {
  const count=Math.floor((Date.parse(end)-Date.parse(start))/86400000)+1
  return Number.isFinite(count)&&count>0&&count<=366 ? Array.from({length:count},(_,i)=>new Date(Date.parse(start)+i*86400000).toISOString().slice(0,10)) : []
}
export function TripPlanStages({ request, trip, stages, onChange, disabled }: {
  request: ProfileRequest; trip: TravelTrip; stages: TripStage[]; onChange: (stages: TripStage[])=>void; disabled: boolean
}) {
  const t=useUiTranslation()
  const days=plannerDays(trip.startDate,trip.endDate)
  const [day,setDay]=useState('')
  const current=days.includes(day)?day:days[0]
  const invalid=stages.some(s=>!days.includes(s.day))
  function update(id:string, patch:Partial<TripStage>) {onChange(stages.map(s=>s.id===id?{...s,...patch}:s))}
  return <section className="grid min-w-0 gap-3 border-t border-border-subtle pt-4">
    <div className="flex flex-wrap items-center justify-between gap-2"><strong>{t('profile.previewItinerary')}</strong><Button type="button" variant="outline" disabled={disabled||!current} onClick={()=>onChange([...stages,{id:crypto.randomUUID(),day:current,note:'',placeId:null,postId:null}])}><Plus size={16}/>{t('profile.travelAddStage')}</Button></div>
    {days.length>0&&<nav className="flex gap-2 overflow-x-auto pb-1">{days.map((d,i)=><Button key={d} type="button" size="sm" variant={current===d?'secondary':'outline'} aria-pressed={current===d} onClick={()=>setDay(d)}>{t('profile.previewDay')} {i+1}</Button>)}</nav>}
    {current&&<small className="text-muted-foreground">{current}</small>}
    {invalid&&<p role="alert" className="text-destructive">{t('profile.tripWriteFailed')}</p>}
    {stages.filter(s=>s.day===current||!days.includes(s.day)).map(s=><article key={s.id} className="grid gap-2 rounded-ui-md border border-border-subtle p-3">
      <div className="flex items-center gap-2"><select aria-label={t('profile.previewDay')} value={s.day} disabled={disabled} className="min-w-0 flex-1 rounded-ui-md border border-border bg-card p-2" onChange={e=>update(s.id,{day:e.target.value})}>{!days.includes(s.day)&&<option value={s.day}>{s.day}</option>}{days.map(d=><option key={d} value={d}>{d}</option>)}</select><Button type="button" variant="ghost" size="icon" disabled={disabled} aria-label={t('common.clear')} onClick={()=>onChange(stages.filter(a=>a.id!==s.id))}><X size={18}/></Button></div>
      <label className="grid gap-1 text-ui-label">{t('profile.travelNotes')}<Input value={s.note} maxLength={2000} disabled={disabled} onChange={e=>update(s.id,{note:e.target.value})}/></label>
      <TripPlaceSearch request={request} value={s.placeId} selectedLabel={s.placeName} disabled={disabled} onSelect={p=>update(s.id,{placeId:p?.id??null,placeName:p?.name})}/>
    </article>)}
  </section>
}
