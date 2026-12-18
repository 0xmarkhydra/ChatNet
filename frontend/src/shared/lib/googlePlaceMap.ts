import { importLibrary, setOptions } from '@googlemaps/js-api-loader'
import type { MapCheckIn } from './mapCheckIn'

let configured = false
export async function openGooglePlaceMap(
  key: string,
  locale: string,
  host: HTMLElement,
  search: HTMLElement,
  placeholder: string,
  start: MapCheckIn | null,
  select: (pin: MapCheckIn, drag?: boolean) => void,
  fail: () => void,
  pending: (busy: boolean) => void,
  signal: AbortSignal,
) {
  if (!configured) {
    setOptions({ key, v: 'weekly', language: locale })
    configured = true
  }
  const [{ Map }, { AdvancedMarkerElement }, { PlaceAutocompleteElement }] = await Promise.all([
    importLibrary('maps'),
    importLibrary('marker'),
    importLibrary('places'),
  ])
  if (signal.aborted) return
  const coords = (pin: MapCheckIn) => ({ lat: pin.latitude, lng: pin.longitude })
  const map = new Map(host, {
    center: start ? coords(start) : { lat: 21.03, lng: 105.85 },
    zoom: start ? 16 : 13,
    mapId: import.meta.env.VITE_GOOGLE_MAP_ID || 'DEMO_MAP_ID',
    streetViewControl: false,
    mapTypeControl: false,
    fullscreenControl: false,
  })
  const marker = new AdvancedMarkerElement({ map, gmpDraggable: true })
  const input = new PlaceAutocompleteElement({ placeholder })
  search.replaceChildren(input)
  let version = 0
  const cancel = () => {
    version++
    pending(false)
  }
  const listeners = [
    map.addListener('idle', () => {
      const bounds = map.getBounds()
      if (bounds) input.locationBias = bounds
    }),
    map.addListener('click', (e: google.maps.MapMouseEvent) => {
      if (!e.latLng) return
      e.stop()
      cancel()
      select({ latitude: e.latLng.lat(), longitude: e.latLng.lng(), name: '' })
    }),
    marker.addListener('dragend', () => {
      const p = marker.position
      if (!p) return
      cancel()
      select({ latitude: p.lat, longitude: p.lng, name: '' }, true)
    }),
  ]
  input.addEventListener('input', cancel, { signal })
  input.addEventListener(
    'gmp-error',
    () => {
      cancel()
      fail()
    },
    { signal },
  )
  input.addEventListener(
    'gmp-select',
    async (event) => {
      const id = ++version
      pending(true)
      try {
        const place = event.placePrediction.toPlace()
        await place.fetchFields({ fields: ['location', 'formattedAddress'] })
        if (signal.aborted || id !== version) return
        if (!place.location) throw Error('Missing point')
        const pin = {
          latitude: place.location.lat(),
          longitude: place.location.lng(),
          name: (event.placePrediction.mainText?.text || place.formattedAddress || '').slice(0, 120),
        }
        select(pin)
        map.setCenter(coords(pin))
        map.setZoom(17)
      } catch {
        if (!signal.aborted && id === version) fail()
      } finally {
        if (!signal.aborted && id === version) pending(false)
      }
    },
    { signal },
  )
  signal.addEventListener(
    'abort',
    () => {
      listeners.forEach((l) => l.remove())
      marker.map = null
      input.remove()
      host.replaceChildren()
    },
    { once: true },
  )
  return {
    show(pin: MapCheckIn) {
      marker.position = coords(pin)
    },
    center(pin: MapCheckIn) {
      cancel()
      map.setCenter(coords(pin))
      map.setZoom(17)
    },
  }
}
