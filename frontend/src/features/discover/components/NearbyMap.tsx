import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { useLatest } from '@/shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { Button } from '@/shared/ui/button'
import { LocateFixed, Plus, Minus, Maximize2, Minimize2 } from 'lucide-react'
import * as maplibregl from 'maplibre-gl'
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url'
import 'maplibre-gl/dist/maplibre-gl.css'
import type { NearbyPlace } from '../lib/nearbyPlaces'

maplibregl.setWorkerUrl(maplibreWorkerUrl)

export default function NearbyMap({ location, places, selected, onSelect, onShowList, catalog = false }: {
  location: { latitude: number; longitude: number }
  catalog?: boolean
  places: Pick<NearbyPlace, 'id' | 'latitude' | 'longitude' | 'name'>[]
  selected: string | null
  onSelect: (id: string) => void
  onShowList: () => void
}) {
  const trUi = useUiTranslation()

  const [cluster, setCluster] = useState<string[]>([])
  const opener = useRef<HTMLButtonElement | null>(null)
  const labels = useLatest(trUi)
  const selectedIds = new Set(cluster)
  const members = cluster.length ? places.filter(place => selectedIds.has(place.id)) : []
  const [expanded,setExpanded]=useState(false)
  const frame=useRef<HTMLDivElement>(null)
  const container = useRef<HTMLDivElement>(null)
  const map = useRef<maplibregl.Map | null>(null)
  const markerButtons = useRef<Map<string, HTMLButtonElement>>(new Map())
  const onSelectRef = useRef(onSelect)
  const selectedRef = useRef(selected)
  useEffect(() => { onSelectRef.current = onSelect; selectedRef.current=selected }, [onSelect,selected])
  const [failed, setFailed] = useState(false)
  const [ready, setReady] = useState(false)
  const [attempt, setAttempt] = useState(0)
  useEffect(() => {
    if (!container.current) return
    setReady(false)
    let instance: maplibregl.Map
    try {
      instance = new maplibregl.Map({
        container: container.current, style: 'https://tiles.openfreemap.org/styles/liberty',
        center: [location.longitude, location.latitude], zoom: 14,
        cooperativeGestures:true,
      })
    } catch {
      const timer = window.setTimeout(() => setFailed(true), 0)
      return () => window.clearTimeout(timer)
    }
    map.current = instance
    let disposed = false
    const resize = new ResizeObserver(() => instance.resize())
    resize.observe(container.current)
    const loadTimeout = window.setTimeout(() => {
      if (!disposed) setFailed(true)
    }, 15000)
    instance.on('error', () => { if (!disposed && !instance.isStyleLoaded()) { setFailed(true); setReady(false) } })
    instance.on('load', () => { if (!disposed) { window.clearTimeout(loadTimeout); setFailed(false); setReady(true) } })
    if (!catalog) new maplibregl.Marker({ color: '#2464ba' }).setLngLat([location.longitude, location.latitude]).addTo(instance)
    return () => { disposed = true; window.clearTimeout(loadTimeout); resize.disconnect(); instance.remove(); map.current = null }
  }, [location.latitude, location.longitude, attempt, catalog])

  useEffect(() => {
    if (!map.current) return
    const instance = map.current
    const buttons = markerButtons.current
    if (catalog && places.length>1) {
      const bounds = new maplibregl.LngLatBounds()
      for (const item of places) bounds.extend([item.longitude, item.latitude])
      instance.fitBounds(bounds, {padding: 42, maxZoom: 14, duration: 0})
    }
    function marker(place:typeof places[number],index:number) {
      const button = document.createElement('button')
      button.className = 'nearby-place-marker size-control-touch! border-primary! bg-card! text-primary! shadow-ui-sm aria-pressed:bg-primary! aria-pressed:text-primary-foreground! aria-pressed:ring-2 aria-pressed:ring-ring focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring'
      const active=place.id===selectedRef.current
      button.classList.toggle('selected',active)
      button.type = 'button'
      button.textContent = String(index + 1)
      button.title = place.name
      button.setAttribute('aria-label', place.name)
      button.setAttribute('aria-pressed', String(active))
      buttons.set(place.id, button)
      button.onclick = () => onSelectRef.current(place.id)
      return new maplibregl.Marker({ element: button }).setLngLat([place.longitude, place.latitude]).addTo(instance)
    }
    // Limit DOM markers for large catalogues. Re-evaluate only after the user stops moving.
    const markers=new Map<string,maplibregl.Marker>()
    const refresh=()=>{
      const cells = new Map<string, { x:number; y:number; indices:number[] }>()
      const spacing = 52
      const keep=new Set<string>()
      const canvas=instance.getContainer()
      places.forEach((place,index)=>{
        const point=instance.project([place.longitude,place.latitude])
        if (point.x < -24 || point.x > canvas.clientWidth+24 || point.y < -24 || point.y > canvas.clientHeight+24) return
        // Also inspect adjacent cells: two pins can straddle an edge just a pixel apart.
        const x = Math.floor(point.x / spacing)
        const y = Math.floor(point.y / spacing)
        for (let dx=-1; dx<=1; dx++) {
          for (let dy=-1; dy<=1; dy++) {
            const group = cells.get((x+dx)+','+(y+dy))
            if (group && Math.abs(group.x-point.x)<spacing && Math.abs(group.y-point.y)<spacing) {
              group.indices.push(index)
              return
            }
          }
        }
        cells.set(x+','+y,{x:point.x,y:point.y,indices:[index]})
      })
      for (const {indices} of cells.values()) {
        const index = indices[0]
        const place = places[index]
        keep.add(place.id)
        if (!markers.has(place.id)) markers.set(place.id, marker(place,index))
        const button = buttons.get(place.id)!
        const grouped = indices.length > 1
        button.textContent = String(indices.length)
        button.classList.toggle('bg-primary!',grouped)
        button.classList.toggle('text-primary-foreground!',grouped)
        button.classList.toggle('bg-card!',!grouped)
        button.classList.toggle('text-primary!',!grouped)
        button.setAttribute('aria-label', grouped ? labels.current('discover.cluster',{count:indices.length}) : place.name)
        button.classList.toggle('ring-4', grouped)
        button.classList.toggle('ring-primary/30', grouped)
        if (grouped) {
          button.setAttribute('aria-haspopup','dialog')
          button.onclick = () => {
            opener.current = button
            setCluster(indices.map(i => places[i].id))
          }
        } else {
          button.removeAttribute('aria-haspopup')
          button.onclick = () => onSelectRef.current(place.id)
        }
      }
      for(const [id,pin] of markers)if(!keep.has(id)){
        pin.remove()
        markers.delete(id)
        buttons.delete(id)
      }
    }
    const dense = catalog && places.length > 1
    if(dense){
      refresh()
      instance.on('moveend',refresh)
      instance.on('resize',refresh)
    }else places.forEach((place,index)=>markers.set(place.id,marker(place,index)))
    return () => {
      if(dense){
        instance.off('moveend',refresh)
        instance.off('resize',refresh)
      }
      markers.forEach((marker) => marker.remove())
      buttons.clear()
    }
  }, [places, location.latitude, location.longitude, attempt, catalog, labels])

  useEffect(() => {
    for (const [id, button] of markerButtons.current) {
      const isSelected = id === selected
      button.classList.toggle('selected', isSelected)
      button.setAttribute('aria-pressed', String(isSelected))
    }
    const place = places.find((item) => item.id === selected)
    if (place && !catalog) map.current?.easeTo({ center: [place.longitude, place.latitude], duration: window.matchMedia?.('(prefers-reduced-motion: reduce)').matches ? 0 : 200 })
  }, [places, selected, attempt, catalog])

  const expandLabel=trUi(expanded?'discover.shrinkMap':'discover.expandMap')
  return <div ref={frame} role="region" aria-label={trUi('discover.map')}
    className={'nearby-map isolate overflow-hidden rounded-ui-lg border border-border bg-muted! '+(expanded?'h-[68dvh]! flex-none!':catalog?'h-[clamp(16rem,38dvh,26rem)]!':'app-mobile:h-[34dvh]! app-mobile:flex-none!')}
    onKeyDown={event=>{if(expanded && event.key==='Escape')setExpanded(false)}}>
    {members.length > 0 && <Dialog open onOpenChange={open => { if (!open) setCluster([]) }}>
      <DialogContent aria-describedby={undefined} className="max-w-md gap-3" onCloseAutoFocus={event => {
        if (opener.current?.isConnected) {
          event.preventDefault()
          opener.current.focus({preventScroll:true})
        }
      }}>
        <DialogTitle>{trUi('discover.placeResults',{count:members.length})}</DialogTitle>
        <div className="grid max-h-[60dvh] min-w-0 gap-2 overflow-auto p-1">
          {members.map(place => <Button key={place.id} variant="outline"
            className="h-auto min-h-control-touch justify-start whitespace-normal text-left wrap-anywhere"
            onClick={() => {
              opener.current = null
              setCluster([])
              onSelect(place.id)
            }}>{place.name}</Button>)}
        </div>
      </DialogContent>
    </Dialog>}
    <div ref={container} className="nearby-map-canvas" />
    {!ready && !failed && <span role="status" className="absolute left-3 top-3 rounded-ui-md bg-card p-2 text-ui-label">{trUi('discover.loadingMap')}</span>}
    {ready && !failed && <Button size="icon" variant="outline" aria-label={expandLabel} title={expandLabel} aria-pressed={expanded}
      className="absolute left-2 top-2 size-control-touch bg-card shadow-ui-sm" onClick={()=>{
        setExpanded(!expanded)
        if(!expanded)window.requestAnimationFrame?.(()=>frame.current?.scrollIntoView?.({block:'nearest'}))
      }}>{expanded?<Minimize2 size={18}/>:<Maximize2 size={18}/>}</Button>}
    {failed && <div className="nearby-map-error rounded-ui-md bg-card! text-foreground shadow-ui-sm [&>button]:min-h-control-touch [&>button]:rounded-ui-md! [&>button]:border-border!" role="alert">{trUi('discover.placeMapError')} <button type="button" onClick={onShowList}>{trUi("discover.listView")}</button><button type="button" onClick={() => { setFailed(false); setAttempt((value) => value + 1) }}>{trUi("common.retry")}</button></div>}
    <div className="nearby-map-controls [&>button]:grid [&>button]:size-control-touch [&>button]:place-items-center [&>button]:rounded-ui-md! [&>button]:border-border! [&>button]:text-foreground [&>button]:shadow-ui-sm">
      {!catalog && <button type="button" disabled={failed || !ready} title={trUi("discover.myLocation")} aria-label={trUi("discover.myLocation")} onClick={() => map.current?.easeTo({ center: [location.longitude, location.latitude], zoom: 14 })}><LocateFixed size={20} /></button>}
      <button type="button" disabled={failed || !ready} title={trUi("discover.zoomIn")} aria-label={trUi("discover.zoomIn")} onClick={() => map.current?.zoomIn()}><Plus size={20} /></button>
      <button type="button" disabled={failed || !ready} title={trUi("discover.zoomOut")} aria-label={trUi("discover.zoomOut")} onClick={() => map.current?.zoomOut()}><Minus size={20} /></button>
    </div>
  </div>
}
