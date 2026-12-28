import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { ArrowUpRight, LocateFixed, Plus, Minus } from 'lucide-react'
import type { Map as StreetMap } from 'maplibre-gl'
import 'maplibre-gl/dist/maplibre-gl.css'
import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'
import { useUiLocale, useUiTranslation, formatUiDate } from '@/shared/i18n/locale'
import boundaries from '../assets/travel-boundaries.json'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { vietnamLabels } from '../utils/vietnamLabels'
import { journeyEvents } from './JourneyHighlights'
import { regionCenter, MapSources } from './ProfileRegionMap'
import TravelCover from './TravelCover'

export type Destination = {
  id: string
  label: string
  country: string
  description: string
  image: ReactNode
  point: [number, number]
} & ({ href: string } | { open: () => void })
const merc = (lat: number) =>
  (Math.asinh(Math.tan((Math.min(85, Math.max(-85, lat)) * Math.PI) / 180)) * 180) / Math.PI
const labels: [string, number, number][] = [
  ['CN', 106, 32],
  ['IN', 78, 22],
  ['JP', 142, 41],
  ['KR', 125, 35],
  ['VN', 107.5, 18.5],
  ['LA', 102.5, 18.1],
  ['TH', 100.7, 16],
  ['KH', 104.7, 12.9],
  ['PH', 123, 10],
  ['ID', 117, -2],
  ['MY', 102, 4],
  ['TW', 121, 23.6],
]
// The packaged geography stores x = longitude + 180 and y = 90 - latitude.
function shapes() {
  return boundaries.world.map(({ code, path }) => ({
    code,
    path: new Path2D(
      path.replace(
        /([ML])([\d.-]+),([\d.-]+)/g,
        (_, op, x, y) => op + (Number(x) - 180) + ',' + (-merc(90 - Number(y))).toFixed(3),
      ),
    ),
  }))
}
type View = { x: number; y: number; scale: number }
function fit(points: Destination[], w: number, h: number, zone: number): View {
  const xs = points.map((p) => p.point[0]),
    ys = points.map((p) => merc(p.point[1]))
  if (points.length && xs.every((x) => x >= 96 && x <= 146) && ys.every((y) => y >= 0 && y <= 48)) {
    return zone === 1
      ? { x: 106.7, y: merc(16), scale: Math.min(w / 15, h / 20) }
      : { x: 120, y: merc(23), scale: Math.min(w / 60, h / 51) }
  }
  if (!points.length) return { x: 0, y: 0, scale: w / 360 }
  const minX = Math.min(...xs),
    maxX = Math.max(...xs),
    minY = Math.min(...ys),
    maxY = Math.max(...ys)
  return {
    x: (minX + maxX) / 2,
    y: (minY + maxY) / 2,
    scale: Math.min((w - 90) / Math.max(12, maxX - minX), (h - 110) / Math.max(12, maxY - minY)),
  }
}
export default function JourneyAtlas({ destinations, initialId = '' }: { destinations: Destination[]; initialId?: string }) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const [zone, setZone] = useState(0),
    [id, setId] = useState(initialId),
    [mode, setMode] = useState<'offline' | 'connecting' | 'street' | 'failed'>('offline')
  const [size, setSize] = useState({ w: 640, h: 500 }),
    [custom, setCustom] = useState<View | null>(null)
  const stage = useRef<HTMLDivElement>(null),
    canvas = useRef<HTMLCanvasElement>(null),
    container = useRef<HTMLDivElement>(null),
    list = useRef<HTMLDivElement>(null)
  const live = useRef<StreetMap | null>(null),
    drag = useRef<{ x: number; y: number; view: View } | null>(null)
  const [streetTarget, setStreetTarget] = useState('')
  const [projected, setProjected] = useState<Record<string, { x: number; y: number }>>({})
  const points = useMemo(
    () => destinations.filter((p) => !zone || (zone === 1) === (p.country === 'VN')),
    [destinations, zone],
  )
  const focused = points.find((p) => p.id === id)
  const selected = focused ?? points[0]
  const { w, h } = size
  const view = custom ?? (focused
    ? { x: focused.point[0], y: merc(focused.point[1]), scale: Math.min(w, h) / 8 }
    : fit(points, w, h, zone))
  const land = useMemo(() => shapes(), [])
  const names = useMemo(() => new Intl.DisplayNames([locale], { type: 'region' }), [locale])
  const online = mode === 'connecting' || mode === 'street'
  useEffect(() => {
    const el = stage.current!
    const obs = new ResizeObserver(() => {
      setSize({ w: el.clientWidth, h: el.clientHeight })
      live.current?.resize()
    })
    obs.observe(el)
    return () => obs.disconnect()
  }, [])
  useEffect(() => {
    if (mode === 'street') return
    const c = canvas.current!,
      ctx = c.getContext('2d')
    if (!ctx) return
    const dpr = Math.min(devicePixelRatio || 1, 2)
    c.width = w * dpr
    c.height = h * dpr
    ctx.scale(dpr, dpr)
    ctx.fillStyle = '#c6e4ee'
    ctx.fillRect(0, 0, w, h)
    ctx.save()
    ctx.translate(w / 2 - view.x * view.scale, h / 2 + view.y * view.scale)
    ctx.scale(view.scale, view.scale)
    ctx.strokeStyle = '#b0c7ce'
    ctx.lineWidth = 0.85 / view.scale
    const highlighted = new Set(points.map((p) => p.country))
    for (const { path, code } of land) {
      ctx.fillStyle = highlighted.has(code) ? '#c3e1d0' : '#f4f5ee'
      ctx.fill(path, 'evenodd')
      ctx.stroke(path)
    }
    ctx.restore()
    ctx.fillStyle = '#55767e'
    ctx.font = '600 11px Segoe UI, sans-serif'
    ctx.textAlign = 'center'
    const draw = (name: string, x: number, y: number) =>
      ctx.fillText(name, w / 2 + (x - view.x) * view.scale, h / 2 + (view.y - merc(y)) * view.scale)
    if (view.scale >= 5) {
      for (const [code, x, y] of labels) draw((names.of(code) ?? code).toLocaleUpperCase(locale), x, y)
      draw(t('profile.atlasSea'), 114, 14)
      draw(t('profile.atlasPacific'), 147, 25)
    }
  }, [w, h, view.x, view.y, view.scale, land, mode, names, locale, points, t])
  useEffect(() => {
    if (!online) return
    let cancelled = false
    const timer = setTimeout(() => setMode('failed'), 12000)
    void Promise.all([import('maplibre-gl'), import('maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url')])
      .then(([lib, worker]) => {
        if (cancelled || !container.current) return
        lib.setWorkerUrl(worker.default)
        const map = new lib.Map({
          container: container.current,
          style: 'https://tiles.openfreemap.org/styles/positron',
          center: [120, 23],
          zoom: 3,
          renderWorldCopies: false,
          dragRotate: false,
          attributionControl: { compact: true },
        })
        live.current = map
        map.once('load', () => {
          if (!cancelled) {
            clearTimeout(timer)
            setMode('street')
          }
        })
      })
      .catch(() => {
        if (!cancelled) setMode('failed')
      })
    return () => {
      cancelled = true
      clearTimeout(timer)
      live.current?.remove()
      live.current = null
    }
  }, [online])
  function fitStreet(map: StreetMap, destinations: Destination[]) {
    if (!destinations.length) { map.jumpTo({ center: [0, 0], zoom: 1 }); return }
    const xs = destinations.map((p) => p.point[0]),
      ys = destinations.map((p) => p.point[1])
    map.fitBounds(
      [
        [Math.min(...xs), Math.min(...ys)],
        [Math.max(...xs), Math.max(...ys)],
      ],
      { maxZoom: 6, padding: 60, duration: 0 },
    )
  }
  useEffect(() => {
    const map = live.current
    if (mode !== 'street' || !map) return
    const project = () => setProjected(Object.fromEntries(points.map(p => [p.id, map.project(p.point)])))
    map.on('move', project)
    map.on('resize', project)
    const target = points.find(p => p.id === streetTarget)
    if (target) map.jumpTo({ center: target.point, zoom: target.country === 'VN' ? 8 : 5 })
    else fitStreet(map, points)
    project()
    return () => { map.off('move', project); map.off('resize', project) }
  }, [mode, points, streetTarget])
  function reset() {
    setCustom(fit(points, w, h, zone))
    if (live.current) fitStreet(live.current, points)
  }
  function focus(p: Destination) {
    setId(p.id)
    if (mode === 'street') live.current?.flyTo({ center: p.point, zoom: 10, duration: 650 })
    else setCustom({ x: p.point[0], y: merc(p.point[1]), scale: Math.max(view.scale, Math.min(w, h) / 12) })
    list.current?.querySelector<HTMLElement>('[data-place="' + p.id + '"]')?.scrollIntoView({ block: 'nearest' })
  }
  function zoom(factor: number) {
    if (mode === 'street') {
      live.current?.zoomTo(live.current.getZoom() + Math.sign(factor - 1))
      return
    }
    setCustom({ ...view, scale: Math.min(550, Math.max(w / 360, view.scale * factor)) })
  }
  const action = selected && <><ArrowUpRight />{t('profile.atlasView', { name: selected.label })}</>
  const optionKeys = ['profile.travelFilterAll', 'profile.travelMapVietnam', 'profile.travelAbroad'] as const
  return (
    <div className="grid min-w-0 gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex flex-wrap gap-1">
          {optionKeys.map((k, i) => (
            <Button
              key={k}
              size="sm"
              variant="ghost"
              className={cn('bg-muted text-muted-foreground', zone === i && 'bg-primary/10 text-primary')}
              aria-pressed={zone === i}
              onClick={() => {
                setStreetTarget('')
                setZone(i)
                setId('')
                setCustom(null)
                list.current?.scrollTo(0, 0)
              }}
            >
              {t(k)}
            </Button>
          ))}
        </div>
        <Button
          variant="secondary"
          size="sm"
          className="text-primary"
          onClick={() => {
            setCustom(null)
            setStreetTarget(id)
            setMode(online ? 'offline' : 'connecting')
          }}
        >
          {t(
            mode === 'street'
              ? 'profile.atlasOffline'
              : mode === 'connecting'
                ? 'common.loading'
                : 'profile.atlasStreet',
          )}
        </Button>
      </div>
      {mode === 'failed' && <small role="status">{t('profile.atlasFailure')}</small>}
      <div className="grid min-w-0 grid-cols-1 gap-4 md:grid-cols-[minmax(0,1fr)_minmax(230px,24%)]">
        <div
          className="relative isolate h-[38dvh] min-h-56 overflow-hidden rounded-xl bg-muted md:h-[min(64dvh,560px)]"
          ref={stage}
        >
          <canvas
            ref={canvas}
            className="absolute inset-0 size-full touch-none cursor-grab active:cursor-grabbing"
            onWheel={(e) => zoom(e.deltaY < 0 ? 1.22 : 1 / 1.22)}
            onPointerDown={(e) => {
              e.currentTarget.setPointerCapture(e.pointerId)
              drag.current = { x: e.clientX, y: e.clientY, view }
            }}
            onLostPointerCapture={() => (drag.current = null)}
            onPointerMove={(e) => {
              const d = drag.current
              if (d)
                setCustom({
                  ...d.view,
                  x: d.view.x - (e.clientX - d.x) / d.view.scale,
                  y: d.view.y + (e.clientY - d.y) / d.view.scale,
                })
            }}
          />
          <div
            ref={container}
            className={cn('absolute inset-0', mode !== 'street' && 'pointer-events-none invisible')}
          />
          {points.map((p) => {
            const [lon, lat] = p.point
            const pos = mode === 'street' ? projected[p.id] : null
            const left = pos?.x ?? w / 2 + (lon - view.x) * view.scale,
              top = pos?.y ?? h / 2 + (view.y - merc(lat)) * view.scale
            const active = p === selected
            return (
              <button
                key={p.id}
                type="button"
                aria-label={p.label}
                aria-pressed={active}
                style={{ left, top }}
                onClick={() => focus(p)}
                className={cn(
                  'group absolute grid size-6 -translate-1/2 cursor-pointer place-items-center rounded-full border-0 bg-transparent p-0 hover:z-20',
                  active && 'z-10',
                )}
              >
                <span
                  className={cn(
                    'size-4 rounded-full border-3 border-solid border-white bg-primary shadow-md',
                    active && 'size-5 bg-orange-500 ring-4 ring-orange-500/25',
                  )}
                />
                <span
                  className={cn(
                    'pointer-events-none absolute bottom-full mb-1 rounded-lg bg-slate-900 px-2 py-1 text-xs font-semibold whitespace-nowrap text-white',
                    !active && 'hidden group-hover:block group-focus-visible:block',
                  )}
                >
                  {p.label}
                </span>
              </button>
            )
          })}
          <div className="absolute end-3 bottom-9 z-30 grid gap-2 md:top-3 md:bottom-auto">
            {[Plus, Minus, LocateFixed].map((Icon, i) => (
              <Button
                size="icon"
                variant="secondary"
                key={i}
                className="bg-card shadow-ui-sm"
                aria-label={t((['profile.atlasIn', 'profile.atlasOut', 'profile.atlasFit'] as const)[i])}
                onClick={() => (i === 2 ? reset() : zoom(i ? 1 / 1.5 : 1.5))}
              >
                <Icon />
              </Button>
            ))}
          </div>
          {mode !== 'street' && (
            <div className="absolute end-0 bottom-0 rounded-tl-lg bg-white/95 px-2 py-1 text-ui-fine text-slate-700">
              Natural Earth · {t('profile.atlasOffline')}
            </div>
          )}
        </div>
        <div className="flex min-h-0 flex-col gap-2 md:h-[min(64dvh,560px)]">
          <strong>
            {points.length} {t('profile.previewDestinations')}
          </strong>
          <div
            ref={list}
            className="grid max-h-40 content-start overflow-y-auto overscroll-contain md:max-h-none md:flex-1"
          >
            {points.map((p) => (
              <button
                key={p.id}
                data-place={p.id}
                aria-pressed={p === selected}
                onClick={() => focus(p)}
                className={cn(
                  'flex w-full cursor-pointer items-center gap-3 rounded-xl border-0 bg-transparent p-2 text-start text-foreground hover:bg-muted',
                  p === selected && 'bg-primary/10 text-primary',
                )}
              >
                <span className="block h-11 w-14 shrink-0 overflow-hidden rounded-lg">{p.image}</span>
                <span className="grid min-w-0 gap-1">
                  <strong className="truncate text-sm">{p.label}</strong>
                  <small className="text-muted-foreground">{p.description}</small>
                </span>
              </button>
            ))}
          </div>
          {!selected ? (
            <p>{t('profile.previewNoMatchingDataYet')}</p>
          ) : 'href' in selected ? (
            <Button asChild className="box-border w-full no-underline">
              <a href={selected.href} target="_blank" rel="noopener noreferrer">{action}</a>
            </Button>
          ) : (
            <Button className="w-full" onClick={selected.open}>{action}</Button>
          )}
        </div>
      </div>
      <MapSources external={mode === 'street'} />
    </div>
  )
}

export function PassportAtlas({
  passport,
  target,
}: {
  passport: TravelPassportState
  target: { code: string; name: string; saved: boolean }
}) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const compatible =
    passport.data?.geographyVersion === boundaries.version &&
    passport.data?.catalogVersion === boundaries.catalogVersion
  if (!compatible) return <p>{t('profile.travelMapUnavailable')}</p>
  const events = journeyEvents(passport, locale)
  const visit = events.find(v => v.code === target.code)
  // Preview unvisited provinces without changing the passport or inventing a visit date.
  const preview = visit ?? { code: target.code, label: target.name, world: false, firstVisitedAt: null }
  const destinations = [preview, ...events.filter(v => v.code !== target.code)]
    .filter((v) => v.code !== 'VN' || (preview.world && !passport.data?.provinces?.length))
    .flatMap((v) => {
      const pin = !v.world && vietnamLabels[v.code]
      const shape = v.world && boundaries.world.find(s => s.code === v.code)
      const point: [number, number] | null = pin
        ? [102 + pin.x / 100, 24 - pin.y / 100]
        : shape ? regionCenter(shape.path) : null
      if (!point) return []
      return [
        {
          id: v.code,
          label: v.label,
          country: v.world ? v.code : 'VN',
          point,
          description: v.firstVisitedAt
            ? t('profile.travelFirstRecorded', { date: formatUiDate(v.firstVisitedAt, locale, { dateStyle: 'medium' }) })
            : t(target.saved ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded'),
          image: <TravelCover destination={v.label} className="size-full object-cover" />,
          href: 'https://www.google.com/maps/search/?api=1&query=' +
            encodeURIComponent(v.world ? v.label : v.label + ', ' + t('profile.travelMapVietnam')),
        },
      ]
    })
  if (destinations[0]?.id !== target.code) return <p>{t('profile.travelMapUnavailable')}</p>
  return (
    <>
      <JourneyAtlas key={target.code} destinations={destinations} initialId={target.code} />
      <small className="text-muted-foreground">{t('profile.atlasApproximate')}</small>
    </>
  )
}
