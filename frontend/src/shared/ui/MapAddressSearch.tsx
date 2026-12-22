import { useEffect, useId, useRef, useState } from 'react'
import { useUiLocale, useUiTranslation } from '../i18n/locale'
import type { MapCheckIn } from '../lib/mapCheckIn'
import { SearchField } from './search-field'
import { PlaceSearchResults } from './place-search-results'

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
  onSelect: (pin: MapCheckIn & { address?: string }) => void
}) {
  const t = useUiTranslation(),
    locale = useUiLocale(),
    id = useId()
  const root = useRef<HTMLDivElement>(null)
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
  useEffect(() => {
    if (!show) return
    const outside = (event: PointerEvent) => {
      if (event.target instanceof Node && !root.current?.contains(event.target)) setOpen(false)
    }
    document.addEventListener('pointerdown', outside)
    return () => document.removeEventListener('pointerdown', outside)
  }, [show])
  function choose(pin: Result) {
    setOpen(false)
    setText('')
    onSelect(pin)
  }
  return (
    <div ref={root} className="relative min-w-0" onBlur={event => { if (event.relatedTarget && !event.currentTarget.contains(event.relatedTarget)) setOpen(false) }}>
      <SearchField
        role="combobox"
        autoComplete="off"
        aria-autocomplete="list"
        aria-expanded={show}
        aria-controls={show ? id : undefined}
        aria-activedescendant={show && results[active] ? id + '-' + active : undefined}
        placeholder={t('feed.mapSearch')}
        aria-label={t('feed.mapSearch')}
        value={text}
        disabled={disabled}
        onFocus={() => {
          setOpen(true)
          setState('loading')
          setActive(-1)
        }}
        onClick={() => { if (!open) { setOpen(true); setState('loading'); setActive(-1) } }}
        onValueChange={(value) => {
          setText(value)
          setOpen(true)
          setActive(-1)
          if (value.trim() !== query) setState('loading')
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
            document.getElementById(id + '-' + next)?.scrollIntoView?.({ block: 'nearest' })
          }
        }}
      />
      {show && <PlaceSearchResults id={id} label={t('feed.mapSearch')} active={active}
        items={results.map(item => ({ key: item.name+'|'+item.address, name: item.name, description: item.address }))}
        onSelect={index => choose(results[index])} loading={state === 'loading'}
        message={state === 'failed' || (!results.length && state !== 'loading') ?
          <p role="status" className="m-0 p-3 text-center text-ui-caption text-muted-foreground">{t(state === 'failed' ? 'feed.mapLookupFailed' : 'common.noResults')}</p> : null}
        footer={'Photon · © OpenStreetMap'}/>}
    </div>
  )
}
