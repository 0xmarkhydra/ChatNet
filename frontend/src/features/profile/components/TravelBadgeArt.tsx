import { cn } from '@/shared/lib/utils'
import type { TravelBadgeCode } from '../utils/travelBadgeLevels'

const files = import.meta.glob<string>('../assets/badges/*.webp', { eager: true, query: '?url', import: 'default' })
const url = (name: string) => files[`../assets/badges/${name}.webp`]

/** Level 0 is locked and previews the bronze frame. */
export default function TravelBadgeArt({ code, level, className }: { code: TravelBadgeCode; level: number; className?: string }) {
  const frame = Math.max(1, level)
  return (
    <span aria-hidden="true" className={cn('relative block aspect-square shrink-0', !level && 'opacity-45 grayscale', className)}>
      <img src={url(`frame-${frame}`)} alt="" draggable={false} className="absolute inset-0 size-full" />
      {/* The diamond shield has a smaller, slightly lower opening than the round frames. */}
      <img
        src={url(code + (frame > 2 ? '-rays' : ''))}
        alt=""
        draggable={false}
        className={cn('absolute', frame === 5 ? 'start-[27.85%] top-[28.48%] size-[44.3%]' : 'start-[23.42%] top-[23.42%] size-[53.16%]')}
      />
    </span>
  )
}
