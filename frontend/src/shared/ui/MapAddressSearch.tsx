import { useEffect, useId, useState } from 'react'
import { Search, MapPin, LoaderCircle } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '../i18n/locale'
import type { MapCheckIn } from '../lib/mapCheckIn'
import { Input } from './input'

type Result = MapCheckIn & { address: string }
type Feature = { geometry?: { coordinates?: number[] }; properties?: Record<string, unknown> }

async function lookup(q: string, vietnam: boolean, signal: AbortSignal) {
  // Public Photon is for occasional demo use. Configure a dedicated instance for production.
  const url = new URL(import.meta.env.VITE_PHOTON_URL || 'https://photon.komoot.io/api/')
  url.searchParams.set('q', q)
  url.searchParams.set('limit', '8')
  if (vietnam) {
    url.searchParams.set('lang', 'default')
    url.searchParams.set('lat', '16')
    url.searchParams.set('lon', '106')
  }
  return readPlaces(url, signal)
}

export async function reverseAddress(pin: MapCheckIn, signal: AbortSignal) {
  const url = new URL(import.meta.env.VITE_PHOTON_URL || 'https://photon.komoot.io/api/')
  url.pathname = url.pathname.replace(/\/api\/?$/, '/reverse')
  url.searchParams.set('lat', pin.latitude.toFixed(4))
  url.searchParams.set('lon', pin.longitude.toFixed(4))
  url.searchParams.set('lang', 'default')
  url.searchParams.set('limit', '1')
  url.searchParams.set('radius', '0.1')
  const [nearest] = await readPlaces(url, signal)
  if (!nearest) return ''
  return [nearest.name, nearest.address].filter(Boolean).join(', ')
}

async function readPlaces(url: URL, signal: AbortSignal) {
  const response = await fetch(url, { signal, credentials: 'omit', referrerPolicy: 'no-referrer' })
  if (!response.ok) throw Error('Address lookup failed')
  const data = await response.json()
  if (!Array.isArray(data?.features)) throw Error('Invalid results')
  const found = new Map<string, Result>()
  for (const feature of data.features as Feature[]) {
    const p = feature?.properties
    const coords = feature?.geometry?.coordinates
    if (!p || !Array.isArray(coords)) continue
    const [longitude, latitude] = coords
    if (
      !Number.isFinite(latitude) ||
      !Number.isFinite(longitude) ||
      Math.abs(latitude) > 90 ||
      Math.abs(longitude) > 180
    )
      continue
    const field = (key: string) => (typeof p[key] === 'string' ? p[key].trim() : '')
    const street = [field('housenumber'), field('street')].filter(Boolean).join(' ')
    const parts = [
      field('name'),
      street,
      ...['district', 'city', 'county', 'state', 'country'].map(field),
    ].filter(Boolean)
    if (!parts.length) continue
    const [name, ...rest] = [...new Set(parts)]
    const address = rest.join(', ')
    const id = name + '|' + address
    if (!found.has(id)) found.set(id, { name: name.slice(0, 120), address, latitude, longitude })
  }
  return [...found.values()].slice(0, 5)
}

export function MapAddressSearch({
  disabled,
  onSelect,
}: {
  disabled: boolean
  onSelect: (pin: MapCheckIn) => void
}) {
  const t = useUiTranslation(),
    locale = useUiLocale(),
    id = useId()
  const [text, setText] = useState('')
  const [active, setActive] = useState(-1)
  const [open, setOpen] = useState(false)
  const [state, setState] = useState<Result[] | 'loading' | 'failed'>([])
  const query = text.trim()
  const show = open && query.length >= 3 && !disabled
  const results = Array.isArray(state) ? state : []
  useEffect(() => {
    if (!show) return
    const controller = new AbortController()
    const timer = setTimeout(async () => {
      const timeout = setTimeout(() => controller.abort(), 8000)
      try {
        const rows = await lookup(query, locale === 'vi', controller.signal)
        if (!controller.signal.aborted) setState(rows)
      } catch {
        if (!controller.signal.aborted) setState('failed')
      } finally {
        clearTimeout(timeout)
      }
    }, 500)
    const expired = () => setState('failed')
    controller.signal.addEventListener('abort', expired)
    return () => {
      clearTimeout(timer)
      controller.signal.removeEventListener('abort', expired)
      controller.abort()
    }
  }, [query, show, locale])
  function choose(pin: Result) {
    setOpen(false)
    setText('')
    onSelect(pin)
  }
  return (
    <div className="relative min-w-0">
      <Input
        type="search"
        role="combobox"
        autoComplete="off"
        aria-autocomplete="list"
        aria-expanded={show}
        aria-controls={show ? id : undefined}
        aria-activedescendant={show && active >= 0 ? id + active : undefined}
        placeholder={t('feed.mapSearch')}
        aria-label={t('feed.mapSearch')}
        className="pl-9"
        value={text}
        disabled={disabled}
        onFocus={() => {
          setOpen(true)
          setState('loading')
          setActive(-1)
        }}
        onBlur={() => setOpen(false)}
        onChange={(e) => {
          setText(e.target.value)
          setOpen(true)
          setActive(-1)
          if (e.target.value.trim() !== query) setState('loading')
        }}
        onKeyDown={(e) => {
          if (e.nativeEvent.isComposing) return
          if (e.key === 'Escape' && open) {
            e.stopPropagation()
            e.preventDefault()
            setOpen(false)
          }
          if (e.key === 'Enter') {
            e.preventDefault()
            if (show && results.length) choose(results[Math.max(0, active)])
          }
          if (show && results.length && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) {
            e.preventDefault()
            const next =
              e.key === 'ArrowDown'
                ? (active + 1) % results.length
                : active <= 0
                  ? results.length - 1
                  : active - 1
            setActive(next)
            document.getElementById(id + next)?.scrollIntoView?.({ block: 'nearest' })
          }
        }}
      />
      <Search size={17} className="pointer-events-none absolute left-3 top-3 text-muted-foreground" />
      {show && (
        <div className="absolute inset-x-0 top-full z-20 mt-1 overflow-hidden rounded-ui-md border border-border-subtle bg-card shadow-lg">
          <div id={id} role="listbox" aria-label={t('feed.mapSearch')} className="max-h-56 overflow-y-auto">
            {results.map((item, i) => (
              <button
                key={id + i}
                id={id + i}
                type="button"
                role="option"
                tabIndex={-1}
                aria-selected={i === active}
                className="flex w-full items-start gap-2 px-3 py-2 text-left hover:bg-accent aria-selected:bg-accent"
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => choose(item)}
              >
                <MapPin size={16} className="mt-1 shrink-0 text-primary" />
                <span className="min-w-0">
                  <strong className="block truncate text-ui-label">{item.name}</strong>
                  <small className="block truncate text-muted-foreground">{item.address}</small>
                </span>
              </button>
            ))}
          </div>
          <small role="status" className="flex items-center gap-2 px-3 py-2 text-muted-foreground">
            {state === 'loading' ? (
              <LoaderCircle size={16} className="animate-spin" />
            ) : state === 'failed' ? (
              t('feed.mapLookupFailed')
            ) : !results.length ? (
              t('common.noResults')
            ) : null}
            <span className="ml-auto">Photon · © OpenStreetMap</span>
          </small>
        </div>
      )}
    </div>
  )
}
