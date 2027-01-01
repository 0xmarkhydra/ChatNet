import { useEffect, useRef, useState, useSyncExternalStore } from 'react'
import * as maplibregl from 'maplibre-gl'
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url'
import 'maplibre-gl/dist/maplibre-gl.css'
import type { Place } from '@/shared/api/places'
import { prefersReducedMotion } from '@/shared/motion/viewTransition'

maplibregl.setWorkerUrl(maplibreWorkerUrl)

type Props = {
  places: Pick<Place, 'id' | 'name' | 'latitude' | 'longitude'>[]
  selected: string | null
  onSelect: (id: string) => void
  onFailed: () => void
}

// Follows html[data-theme] so the map switches between a light and a dark basemap with the app.
function subscribeTheme(listener: () => void) {
  const observer = new MutationObserver(listener)
  observer.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] })
  return () => observer.disconnect()
}
const darkTheme = () => document.documentElement.dataset.theme === 'dark'

const PIN = 'grid size-9 cursor-pointer place-items-center rounded-full border-2 border-solid border-card bg-primary text-ui-caption font-bold text-primary-foreground shadow-ui-sm motion-safe:transition-transform aria-pressed:scale-125 aria-pressed:bg-foreground aria-pressed:text-background focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring'

/** The map half of the Discover map hero (kept in its own chunk with maplibre). */
export default function DiscoverMapCanvas({ places, selected, onSelect, onFailed }: Props) {
  const dark = useSyncExternalStore(subscribeTheme, darkTheme, () => false)
  const container = useRef<HTMLDivElement>(null)
  const map = useRef<maplibregl.Map | null>(null)
  const pins = useRef(new Map<string, HTMLButtonElement>())
  const onSelectRef = useRef(onSelect)
  const onFailedRef = useRef(onFailed)
  const [ready, setReady] = useState(false)
  useEffect(() => { onSelectRef.current = onSelect; onFailedRef.current = onFailed }, [onSelect, onFailed])

  useEffect(() => {
    if (!container.current || !places.length) return
    let instance: maplibregl.Map
    try {
      instance = new maplibregl.Map({
        container: container.current,
        style: dark ? 'https://tiles.openfreemap.org/styles/dark' : 'https://tiles.openfreemap.org/styles/positron',
        center: [106, 16], zoom: 4.6, cooperativeGestures: true, attributionControl: { compact: true },
      })
    } catch {
      onFailedRef.current()
      return
    }
    map.current = instance
    let disposed = false
    const resize = new ResizeObserver(() => instance.resize())
    resize.observe(container.current)
    // Only a basemap style that never arrives counts as a failure; slow tiles keep filling in.
    let styled = false
    instance.once('styledata', () => { styled = true })
    const timeout = window.setTimeout(() => { if (!disposed && !styled) onFailedRef.current() }, 15000)
    instance.on('error', () => { if (!disposed && !styled) onFailedRef.current() })
    instance.on('load', () => { if (!disposed) { window.clearTimeout(timeout); setReady(true) } })
    const bounds = new maplibregl.LngLatBounds()
    const markers = places.map((place, index) => {
      bounds.extend([place.longitude, place.latitude])
      const button = document.createElement('button')
      button.type = 'button'
      button.className = PIN
      button.textContent = String(index + 1)
      button.title = place.name
      button.setAttribute('aria-label', place.name)
      button.onclick = () => onSelectRef.current(place.id)
      pins.current.set(place.id, button)
      // MapLibre translates the anchor. Scale only the button so zoom never scales its position.
      const anchor = document.createElement('div')
      anchor.className = 'has-aria-pressed:z-10'
      anchor.append(button)
      return new maplibregl.Marker({ element: anchor, subpixelPositioning: true })
        .setLngLat([place.longitude, place.latitude])
        .addTo(instance)
    })
    if (places.length > 1) instance.fitBounds(bounds, { padding: { top: 104, right: 56, bottom: 56, left: 56 }, maxZoom: 9, duration: 0 })
    else instance.jumpTo({ center: [places[0].longitude, places[0].latitude], zoom: 9 })
    const currentPins = pins.current
    return () => {
      disposed = true
      window.clearTimeout(timeout)
      resize.disconnect()
      markers.forEach(marker => marker.remove())
      currentPins.clear()
      instance.remove()
      map.current = null
      setReady(false)
    }
  }, [places, dark])

  useEffect(() => {
    for (const [id, button] of pins.current) button.setAttribute('aria-pressed', String(id === selected))
    const place = places.find(item => item.id === selected)
    if (!place || !map.current || !ready) return
    map.current.easeTo({ center: [place.longitude, place.latitude], zoom: Math.max(map.current.getZoom(), 6.5), duration: prefersReducedMotion() ? 0 : 700 })
  }, [selected, places, ready])

  return <div ref={container} className="size-full bg-(--sovo-surface2)" />
}
