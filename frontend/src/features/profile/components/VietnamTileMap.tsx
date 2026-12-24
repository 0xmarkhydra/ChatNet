import { useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { VIETNAM_TILES } from '../utils/vietnamTiles'

type Props = {
  provinces: { code: string; name: string }[]
  visited: Set<string>
  wished: string[]
  selected?: string
  photoFor: (name: string) => string | undefined
  onSelect: (code: string) => void
}

function Tile({ name, photo }: { name: string; photo?: string }) {
  const [failed, setFailed] = useState(false)
  return <>
    {photo && !failed && <>
      <img alt="" src={photo} loading="lazy" decoding="async" onError={() => setFailed(true)} className="absolute inset-0 -z-20 size-full object-cover" />
      <span className="absolute inset-0 -z-10 bg-black/45" />
    </>}
    <span className={cn('line-clamp-2 wrap-break-word', photo && !failed && 'text-white')}>{name}</span>
  </>
}

// Tab order follows the grid: top to bottom, left to right.
const order = (code: string) => { const tile = VIETNAM_TILES[code]; return tile ? tile[1] * 10 + tile[0] : 0 }

/** Schematic province map drawn for a dark panel. */
export default function VietnamTileMap({ provinces, visited, wished, selected, photoFor, onSelect }: Props) {
  const t = useUiTranslation()
  return <div className="grid min-w-0 gap-3">
    <ul className="m-0 grid w-full list-none auto-rows-fr grid-cols-5 gap-1.5 p-0">
      {[...provinces].sort((a, b) => order(a.code) - order(b.code)).map(province => {
        const tile = VIETNAM_TILES[province.code]
        if (!tile) return null
        const done = visited.has(province.code), want = !done && wished.includes(province.code)
        const state = t(done ? 'profile.travelVisited' : want ? 'profile.travelSavedHere' : 'profile.travelMapNotRecorded')
        const photo = done ? photoFor(province.name) : undefined
        return <li key={province.code} className="grid min-w-0" style={{ gridColumn: tile[0] + 1, gridRow: tile[1] + 1 }}>
          <button type="button" aria-label={province.name + ' · ' + state} aria-pressed={selected === province.code} onClick={() => onSelect(province.code)}
            className={cn('relative isolate grid min-h-11 min-w-0 cursor-pointer place-items-center overflow-hidden rounded-ui-md border-2 border-solid p-0.5 text-center leading-tight hover:brightness-125 focus-visible:outline-2 focus-visible:outline-white aria-pressed:outline-3 aria-pressed:outline-offset-2 aria-pressed:outline-white aria-pressed:outline-solid',
              done ? 'border-amber-300 bg-amber-500 text-white' : want ? 'border-rose-300 bg-white/10 text-rose-200' : 'border-transparent bg-white/10 text-blue-100')}>
            <span className="contents text-ui-caption font-semibold"><Tile key={photo} name={province.name} photo={photo} /></span>
          </button>
        </li>
      })}
    </ul>
    <ul className="m-0 flex list-none flex-wrap justify-center gap-4 p-0 text-ui-caption text-blue-100">
      {([['profile.travelVisited', 'bg-amber-300'], ['profile.travelWish', 'border-2 border-solid border-rose-300'], ['profile.travelMapNotRecorded', 'bg-white/15']] as const).map(([label, swatch]) =>
        <li key={label} className="flex items-center gap-1.5"><span aria-hidden="true" className={cn('box-border size-3 rounded-xs', swatch)} />{t(label)}</li>)}
    </ul>
  </div>
}
