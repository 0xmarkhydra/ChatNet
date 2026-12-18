import { MapAddressSearch, reverseAddress } from './MapAddressSearch'
import { useUiTranslation, useUiLocale, type UiCopyKey } from '@/shared/i18n/locale'
import { useState, useEffect, useRef, useCallback } from 'react'
import { LocateFixed, MapPin } from 'lucide-react'
import * as maplibregl from 'maplibre-gl'
import workerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url'
import 'maplibre-gl/dist/maplibre-gl.css'
import { parseMapCheckIn, type MapCheckIn } from '../lib/mapCheckIn'
import { getCurrentPositionSmart } from '../lib/geolocation'
import { openGooglePlaceMap } from '../lib/googlePlaceMap'
import { Button } from './button'
import { Input } from './input'

maplibregl.setWorkerUrl(workerUrl)
export default function PostMapPicker({
  value,
  disabled,
  onConfirm,
  verifiedOnly = false,
}: {
  value: string
  disabled: boolean
  onConfirm: (pin: MapCheckIn) => void
  verifiedOnly?: boolean
}) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [initial] = useState(() => parseMapCheckIn(value))
  const [point, setPoint] = useState(initial)
  const [name, setName] = useState(initial?.name ?? '')
  const [lookup, setLookup] = useState<MapCheckIn | null>(null)
  const [address, setAddress] = useState('')
  const [lookupFailed, setLookupFailed] = useState(false)
  const automatic = useRef(true)
  const edited = useRef(false)
  const [accuracy, setAccuracy] = useState<number>()
  const [ready, setReady] = useState(false)
  const [locating, setLocating] = useState(false)
  const [pending, setPending] = useState(false)
  const [error, setError] = useState<UiCopyKey | ''>('')
  const [attempt, retry] = useState(0)
  const [fallback, setFallback] = useState(false)
  const key = import.meta.env.VITE_GOOGLE_MAPS_API_KEY?.trim()
  const host = useRef<HTMLDivElement>(null),
    search = useRef<HTMLDivElement>(null)
  const googleMap = useRef<Awaited<ReturnType<typeof openGooglePlaceMap>>>(undefined)
  const libre = useRef<maplibregl.Map | null>(null)
  const version = useRef(0)
  const cancelLocation = useCallback(() => {
    version.current++
  }, [])
  const select = useCallback((pin: MapCheckIn, resolvePin = false) => {
    version.current++
    setLocating(false)
    setError('')
    setPoint(pin)
    edited.current = false
    setName(pin.name)
    setAddress('')
    setLookupFailed(false)
    setLookup((verifiedOnly || automatic.current) && (resolvePin || !pin.name) ? pin : null)
    setAccuracy(undefined)
  }, [verifiedOnly])
  useEffect(() => {
    if (!lookup) return
    const controller = new AbortController()
    let live = true
    const timer = setTimeout(async () => {
      const timeout = setTimeout(() => controller.abort(), 5500)
      try {
        const label = await reverseAddress(lookup, controller.signal)
        if (!live) return
        setAddress(label)
        if (!label) setLookupFailed(true)
        else if (!edited.current) setName(label.slice(0, 120))
      } catch {
        if (live) setLookupFailed(true)
      } finally {
        clearTimeout(timeout)
        if (live) setLookup(null)
      }
    }, 400)
    return () => {
      live = false
      clearTimeout(timer)
      controller.abort()
    }
  }, [lookup])
  const placeholder = t('feed.mapSearch')
  useEffect(() => {
    const node = host.current
    if (!node || !search.current) return
    const controller = new AbortController()
    const { signal } = controller
    if (key && !fallback) {
      const failed = () => {
        if (!signal.aborted) {
          controller.abort()
          setFallback(true)
          setPending(false)
        }
      }
      const timer = window.setTimeout(failed, 15000)
      openGooglePlaceMap(
        key,
        locale,
        node,
        search.current,
        placeholder,
        initial,
        select,
        () => setError('feed.mapSearchFailed'),
        (busy) => {
          if (busy) {
            cancelLocation()
            setLocating(false)
          }
          setPending(busy)
        },
        signal,
      )
        .then((api) => {
          if (!signal.aborted && api) {
            googleMap.current = api
            setReady(true)
          }
        })
        .catch(failed)
        .finally(() => window.clearTimeout(timer))
      return () => {
        cancelLocation()
        window.clearTimeout(timer)
        controller.abort()
        googleMap.current = undefined
      }
    }
    let map: maplibregl.Map
    try {
      map = new maplibregl.Map({
        container: node,
        style: 'https://tiles.openfreemap.org/styles/liberty',
        center: initial ? [initial.longitude, initial.latitude] : [105.85, 21.03],
        zoom: initial ? 16 : 13,
      })
    } catch {
      queueMicrotask(() => {
        if (!signal.aborted) setError('feed.mapOpenFailed')
      })
      return () => controller.abort()
    }
    libre.current = map
    map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right')
    const observer = new ResizeObserver(() => map.resize())
    observer.observe(node)
    map.on('load', () => {
      if (!signal.aborted) {
        setReady(true)
        setError('')
      }
    })
    map.on('error', () => {
      if (!signal.aborted && !map.isStyleLoaded()) setError('feed.mapLoadFailed')
    })
    map.on('click', (e) => {
      if (signal.aborted) return
      const pos = e.lngLat.wrap()
      const label = map
        .queryRenderedFeatures(e.point)
        .map((f) => f.properties?.['name:vi'] || f.properties?.name)
        .find((n) => typeof n === 'string' && n.trim())
      select({ latitude: pos.lat, longitude: pos.lng, name: label?.slice(0, 120) ?? '' }, true)
    })
    return () => {
      cancelLocation()
      controller.abort()
      observer.disconnect()
      map.remove()
      libre.current = null
    }
  }, [initial, key, fallback, attempt, locale, placeholder, select, cancelLocation])
  useEffect(() => {
    if (!point || !ready) return
    if (googleMap.current) {
      googleMap.current.show(point)
      return
    }
    if (!libre.current) return
    const marker = new maplibregl.Marker({ color: '#2464ba', draggable: true })
      .setLngLat([point.longitude, point.latitude])
      .addTo(libre.current)
    marker.on('dragend', () => {
      const pos = marker.getLngLat().wrap()
      select({ latitude: pos.lat, longitude: pos.lng, name: '' }, true)
    })
    return () => {
      marker.remove()
    }
  }, [point, ready, attempt, select, fallback])
  async function locate() {
    if (!navigator.geolocation) {
      setError('feed.mapNoGps')
      return
    }
    const id = ++version.current
    setLocating(true)
    try {
      const { coords } = await getCurrentPositionSmart()
      if (id !== version.current) return
      const pin = { latitude: coords.latitude, longitude: coords.longitude, name: '' }
      select(pin)
      setAccuracy(Math.ceil(coords.accuracy))
      googleMap.current?.center(pin)
      libre.current?.easeTo({ center: [pin.longitude, pin.latitude], zoom: 17 })
    } catch {
      if (id === version.current) {
        setLocating(false)
        setError('feed.mapLocateFailed')
      }
    }
  }
  return (
    <div className="grid min-w-0 gap-2" inert={disabled}>
      <div ref={search} className="min-w-0 empty:hidden" />
      {(!key || fallback) && (
        <MapAddressSearch
          disabled={disabled || !ready}
          onSelect={(pin) => {
            select(pin)
            libre.current?.easeTo({ center: [pin.longitude, pin.latitude], zoom: 17 })
          }}
        />
      )}
      {!verifiedOnly && <label className="flex items-center gap-2 text-ui-caption text-muted-foreground">
        <input
          type="checkbox"
          defaultChecked
          onChange={(e) => {
            automatic.current = e.target.checked
            if (!automatic.current) {
              setLookup(null)
              setLookupFailed(false)
            } else if (point) setLookup(point)
          }}
        />
        {t('feed.mapAutoAddress')}
      </label>}
      <Button
        type="button"
        variant="outline"
        disabled={!ready || disabled || locating || pending}
        onClick={locate}
      >
        <LocateFixed size={18} />
        {t('discover.myLocation')}
        {locating ? '…' : ''}
      </Button>
      <div
        ref={host}
        aria-label={t('common.ui.locationMap')}
        className="h-[min(42vh,300px)] w-full overflow-hidden rounded-xl border border-border-subtle"
      />
      <small>{t('feed.mapHint')}</small>
      {error && (
        <small role="status">
          {t(error)}{' '}
          {!ready && (
            <button
              type="button"
              onClick={() => {
                setError('')
                retry((n) => n + 1)
              }}
            >
              {t('common.retry')}
            </button>
          )}
        </small>
      )}
      {point && (
        <small className="flex items-center gap-1 text-muted-foreground">
          <MapPin size={14} />
          {point.latitude.toFixed(6)}, {point.longitude.toFixed(6)}{' '}
          {accuracy != null && '± ' + accuracy + ' m'}
        </small>
      )}
      <div role="status" className="text-ui-label text-muted-foreground empty:hidden">
        {lookup ? t('feed.mapResolving') : lookupFailed ? t('feed.mapAddressMissing') : address}
      </div>
      <Input
        aria-label={t('common.ui.selectedLocation')}
        placeholder={t('common.ui.optionalPlaceName')}
        value={name}
        maxLength={120}
        disabled={disabled || !point || pending || verifiedOnly}
        onChange={(e) => {
          edited.current = true
          setName(e.target.value)
        }}
      />
      <Button
        type="button"
        disabled={disabled || !point || !ready || pending || locating || !!lookup || (verifiedOnly && (lookupFailed || !name.trim()))}
        onClick={() => point && onConfirm({ ...point, name })}
      >
        {pending ? t('discover.loadingMap') : t('feed.confirmLocation')}
      </Button>
    </div>
  )
}
