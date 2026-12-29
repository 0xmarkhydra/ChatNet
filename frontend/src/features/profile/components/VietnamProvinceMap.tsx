import { useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import boundaries from '../assets/travel-boundaries.json'
import { vietnamLabels } from '../utils/vietnamLabels'
import { MapSources } from './ProfileRegionMap'

type Props = {
  provinces: { code: string; name: string }[]
  visited: Set<string>
  wished: string[]
  selected: string
  onSelect: (code: string) => void
}

const paths = new Map(boundaries.vietnam.map(({ code, path }) => [code, path]))

// The boundary snapshot omits both archipelagos; drawn in free sea space between the leader lines, not to scale.
const islands = [
  { code: '48', name: 'profile.mapHoangSa', x: 990, y: 712, dots: [[-44, -8], [-12, -22], [18, -2], [-22, 10], [44, -18]] },
  { code: '56', name: 'profile.mapTruongSa', x: 990, y: 1578, dots: [[-64, 6], [-36, -14], [-8, 12], [18, -10], [42, 8], [66, -18], [4, -28]] },
] as const

export default function VietnamProvinceMap({ provinces, visited, wished, selected, onSelect }: Props) {
  const t = useUiTranslation()
  const [hovered, setHovered] = useState<string>()
  const active = hovered ?? selected
  const current = vietnamLabels[active]
  const regions = provinces.map(({ code, name }) => {
    const done = visited.has(code), saved = wished.includes(code)
    const state = t(done ? 'profile.travelVisited' : saved ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded')
    const pin = vietnamLabels[code]
    // On narrow panels, make room for the active name among the landmark labels.
    const nearby = current && pin && pin.side === current.side && Math.abs(pin.row - current.row) < 220
    return {
      code, name, pin, path: paths.get(code), label: name + ' · ' + state,
      compact: code === active || (pin?.compact && !nearby),
      fill: done ? 'fill-amber-400' : saved ? 'fill-rose-400' : 'fill-teal-700',
    }
  })

  return <div className="grid min-w-0 gap-3 rounded-ui-lg bg-linear-to-b from-sky-50 to-sky-100 p-2 text-blue-950">
    <select aria-label={t('profile.previewProvincesInVietnam')} value={selected}
      onChange={event => onSelect(event.target.value)}
      className="mx-auto min-h-11 min-w-0 w-full max-w-xs cursor-pointer rounded-ui-md border border-solid border-sky-200 bg-white px-3 text-ui-label font-semibold text-blue-950 focus-visible:outline-primary">
      {regions.map(({ code, label }) => <option key={code} value={code}>{label}</option>)}
    </select>
    <div className="@container/map relative mx-auto w-full max-w-xl" dir="ltr" onPointerLeave={() => setHovered(undefined)}>
      <svg viewBox="0 0 1380 1640" aria-hidden="true" className="block w-full">
        {/* The source uses longitude + 180, 90 - latitude. Leave space on both sides for labels. */}
        <g transform="translate(-27900 -6600) scale(100)" fillRule="evenodd" strokeLinejoin="round">
          {regions.map(({ code, path, fill, label }) => path && (
            <path key={code} data-code={code} d={path} vectorEffect="non-scaling-stroke"
              className={cn('cursor-pointer stroke-sky-50 stroke-1', fill, hovered === code && 'brightness-110')}
              onClick={() => onSelect(code)}
              onPointerEnter={event => { if (event.pointerType === 'mouse') setHovered(code) }}
              onPointerLeave={() => setHovered(undefined)}>
              <title>{label}</title>
            </path>
          ))}
          {paths.has(selected) && <path d={paths.get(selected)} vectorEffect="non-scaling-stroke"
            className={cn('pointer-events-none fill-none stroke-[2.5]', visited.has(selected) ? 'stroke-blue-950' : 'stroke-amber-300')} />}
        </g>
        {islands.map(island => (
          <g key={island.code} className={cn('cursor-pointer', regions.find(region => region.code === island.code)?.fill ?? 'fill-teal-700')} onClick={() => onSelect(island.code)}>
            {island.dots.map(([dx, dy]) => <circle key={dx + ',' + dy} cx={island.x + dx} cy={island.y + dy} r={9} />)}
            <text x={island.x} y={island.y + 44} fontSize={32} textAnchor="middle" className="fill-blue-950 font-semibold">{t(island.name)}</text>
          </g>
        ))}
        {regions.map(({ code, pin, compact }) => pin && (
          <g key={code} className={cn('pointer-events-none', !compact && 'hidden @md/map:block')}>
            <line x1={pin.x + 300} y1={pin.y} x2={pin.side === 'left' ? 270 : 1110} y2={pin.row}
              vectorEffect="non-scaling-stroke" className={code === active ? 'stroke-blue-950 stroke-[1.5]' : 'stroke-blue-950/35'} />
            <circle cx={pin.x + 300} cy={pin.y} r={code === active ? 12 : 6} strokeWidth={4}
              className={cn('stroke-white', code === active ? 'fill-blue-950' : 'fill-blue-800')} />
          </g>
        ))}
      </svg>
      {regions.map(({ code, name, label, pin, compact }) => pin && (
        <button key={code} type="button" aria-label={label} aria-pressed={selected === code}
          style={{ top: (100 * pin.row / 1640) + '%' }}
          onClick={() => onSelect(code)}
          onPointerEnter={event => { if (event.pointerType === 'mouse') setHovered(code) }}
          onPointerLeave={() => setHovered(undefined)}
          className={cn('absolute w-[19.5%] -translate-y-1/2 cursor-pointer rounded-ui-md border-0 px-0.5 py-0 text-ui-caption! leading-tight! font-semibold! focus-visible:outline-2 focus-visible:outline-primary',
            pin.side === 'left' ? 'left-0' : 'right-0',
            compact ? 'min-h-10 @md/map:min-h-0' : 'hidden @md/map:block',
            '@md/map:h-[4.6%]', active === code ? 'bg-blue-950 text-white' : 'bg-transparent text-blue-950 hover:bg-white')}>
          {name}
        </button>
      ))}
    </div>
    <ul className="m-0 flex list-none flex-wrap justify-center gap-x-4 gap-y-1 p-0 text-ui-caption">
      {([['profile.travelVisited', 'bg-amber-400'], ['profile.travelWish', 'bg-rose-400'], ['profile.travelMapNotRecorded', 'bg-teal-700']] as const).map(([label, swatch]) =>
        <li key={label} className="flex items-center gap-1.5"><span aria-hidden="true" className={cn('size-3 rounded-xs', swatch)} />{t(label)}</li>)}
    </ul>
    <MapSources external={false} />
  </div>
}
