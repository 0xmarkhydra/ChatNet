import { useUiTranslation } from '@/shared/i18n/locale'
import land from '../assets/passport-land.svg'

type Pin = { latitude: number; longitude: number; name: string }

export default function ProfileFootprintMap({ pins }: { pins: Pin[] }) {
  const t = useUiTranslation()
  const dots = pins.map(pin => ({ x: 180 + pin.longitude, y: 90 - pin.latitude, name: pin.name }))
  // Use a regional view for a new passport. Expand the frame for international check-ins.
  let west = 281, east = 292, north = 66, south = 82
  if (dots.length) {
    west = east = dots[0].x
    north = south = dots[0].y
    for (const { x, y } of dots) {
      west = Math.min(west, x)
      east = Math.max(east, x)
      north = Math.min(north, y)
      south = Math.max(south, y)
    }
  }
  const width = Math.max(5, (east - west) * 1.2, (south - north) * 2.64)
  const height = width / 2.2
  const radius = width / 95
  return <figure className="relative m-0 overflow-hidden rounded-ui-lg bg-indigo-50">
    <svg role="img" aria-label={t('profile.footprint')} viewBox={[(east + west - width) / 2, (north + south - height) / 2, width, height].join(' ')} className="block aspect-[2.2] w-full">
      <image href={land} width="360" height="180" />
      {dots.map(({ x, y, name }, index) => <circle key={index} cx={x} cy={y} r={radius} strokeWidth={radius / 3} className="fill-indigo-700 stroke-white"><title>{name}</title></circle>)}
    </svg>
    {!dots.length && <figcaption className="absolute inset-x-0 bottom-2 mx-auto w-fit max-w-[95%] rounded-full bg-white/95 px-3 py-1 text-center text-xs font-semibold text-indigo-900">{t('profile.noMapPins')}</figcaption>}
  </figure>
}
