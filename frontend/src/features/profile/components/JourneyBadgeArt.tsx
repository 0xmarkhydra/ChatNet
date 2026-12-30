import type { LucideIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'

const poly = (points: number, radius: number, inner?: number, start = -90) => {
  const count = inner ? points * 2 : points
  return 'M' + Array.from({ length: count }, (_, i) => {
    const angle = (start + i * 360 / count) * Math.PI / 180
    const r = inner && i % 2 ? inner : radius
    return `${(50 + r * Math.cos(angle)).toFixed(1)} ${(50 + r * Math.sin(angle)).toFixed(1)}`
  }).join('L') + 'Z'
}
const outlines = {
  stamp: poly(22, 48, 43),
  hex: poly(6, 49),
  octa: poly(8, 49, undefined, -67.5),
  burst: poly(12, 49, 39),
  rosette: poly(16, 48, 42),
  shield: 'M50 2L92 15V48C92 74 73 90 50 98C27 90 8 74 8 48V15Z',
  arch: 'M8 96V45C8 21 27 3 50 3S92 21 92 45V96Z',
  flower: 'M50 3C64 3 66 14 70 18S92 21 93 36S84 46 84 50S95 62 92 70S76 77 73 81S66 97 50 97S31 85 27 81S9 79 8 70S16 54 16 50S5 40 8 30S24 23 27 19S36 3 50 3Z',
  ticket: 'M6 14H94V38A12 12 0 0 0 94 62V86H6V62A12 12 0 0 0 6 38Z',
  squircle: 'M50 4C88 4 96 12 96 50S88 96 50 96S4 88 4 50S12 4 50 4Z',
  pennant: 'M10 4H90V96L50 76L10 96Z',
}
export type BadgeShape = keyof typeof outlines

/** Bronze, silver, gold, platinum, diamond. */
export const tierRims = ['stroke-amber-700', 'stroke-slate-400', 'stroke-amber-400', 'stroke-cyan-300', 'stroke-violet-400']
export const tierFills = ['bg-amber-700', 'bg-slate-400', 'bg-amber-400', 'bg-cyan-300', 'bg-violet-400']

export default function JourneyBadgeArt({ Icon, earned, shape = 'hex', tint = 'text-primary', tier = 3, code, className }: { Icon: LucideIcon; earned: boolean; shape?: BadgeShape; tint?: string; tier?: number; code?: string; className?: string }) {
  const outline = outlines[shape]
  return <span aria-hidden="true" data-emblem={code} data-tier={earned ? tier : 0} className={cn('relative grid aspect-square shrink-0 place-items-center', earned ? tint : 'text-muted-foreground/60', className)}>
    <svg viewBox="-3 -3 106 106" className={cn('absolute inset-0 size-full', earned && 'drop-shadow-md')}>
      <path d={outline} className={earned ? cn('fill-current', tierRims[tier - 1]) : 'fill-muted stroke-border'} strokeWidth={earned ? 6 : 2} strokeLinejoin="round" strokeDasharray={earned ? undefined : '4 4'}/>
      <path d={outline} transform="translate(9 9) scale(.82)" fill="none" className={earned ? 'stroke-white' : 'stroke-border'} strokeOpacity=".65" strokeWidth="1.4"/>
      {earned && <path d="M24 74L38 62L48 70L62 57L78 74" fill="none" stroke="white" strokeWidth="2.5" strokeOpacity=".4" strokeLinecap="round" strokeLinejoin="round"/>}
    </svg>
    <Icon className={cn('relative -mt-[4%] size-[36%]', earned && 'text-white')} strokeWidth={1.8}/>
  </span>
}
