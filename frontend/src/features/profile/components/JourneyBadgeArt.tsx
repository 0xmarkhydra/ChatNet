import type { LucideIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'

const outlines = {
  hexagon: 'M60 5 109 32V78L60 114 11 78V32Z',
  circle: 'M60 6a54 54 0 1 1 0 108 54 54 0 1 1 0-108Z',
  shield: 'M60 5 108 20V62Q108 96 60 115 12 96 12 62V20Z',
  octagon: 'M38 8H82L112 38V82L82 112H38L8 82V38Z',
  ticket: 'M22 10H98Q110 10 110 22V46Q96 60 110 74V98Q110 110 98 110H22Q10 110 10 98V74Q24 60 10 46V22Q10 10 22 10Z',
}
export type BadgeShape = keyof typeof outlines

export default function JourneyBadgeArt({ Icon, earned, shape = 'hexagon', tint = 'text-primary', className }: { Icon: LucideIcon; earned: boolean; shape?: BadgeShape; tint?: string; className?: string }) {
  const outline = outlines[shape]
  return <span aria-hidden="true" className={cn('relative grid aspect-square shrink-0 place-items-center', earned ? tint : 'text-muted-foreground/50', className)}>
    <svg viewBox="0 0 120 120" className={cn('absolute inset-0 size-full', earned && 'drop-shadow-md')}>
      <path d={outline} className={earned ? 'fill-current stroke-current' : 'fill-muted stroke-current'} strokeWidth={earned ? 6 : 2} strokeLinejoin="round" strokeDasharray={earned ? undefined : '5 4'}/>
      {earned && <path d={outline} transform="translate(60 60) scale(.8) translate(-60 -60)" fill="none" stroke="white" strokeOpacity=".45" strokeWidth="2"/>}
    </svg>
    <Icon className={cn('relative size-[42%]', earned && 'text-white')} strokeWidth={1.8}/>
  </span>
}
