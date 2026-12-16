import { useId } from 'react'
import type { LucideIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'

export default function JourneyBadgeArt({ Icon, earned, className }: { Icon: LucideIcon; earned: boolean; className?: string }) {
  const id = useId(), metal = id + '-metal', enamel = id + '-enamel'
  return <span aria-hidden="true" className={cn('relative grid aspect-square shrink-0 place-items-center', className)}>
    <svg viewBox="0 0 120 120" className="absolute inset-0 size-full drop-shadow-md">
      <defs>
        <linearGradient id={metal} x1="0" y1="0" x2="1" y2="1">
          <stop stopColor={earned ? '#fff0ae' : '#f6f8fb'}/><stop offset=".35" stopColor={earned ? '#ca8b30' : '#8895a5'}/><stop offset=".56" stopColor={earned ? '#fff6c9' : '#e2e8ef'}/><stop offset="1" stopColor={earned ? '#9c5b18' : '#687785'}/>
        </linearGradient>
        <radialGradient id={enamel} cx=".35" cy=".18" r=".9"><stop stopColor={earned ? '#75cbd1' : '#d7dfe7'}/><stop offset="1" stopColor={earned ? '#085d70' : '#758392'}/></radialGradient>
      </defs>
      <path d="M60 5 109 32V78L60 114 11 78V32Z" fill={'url(#'+metal+')'} stroke={earned ? '#9b651e' : '#687785'} strokeWidth="2"/>
      <path d="M60 12 102 36V75L60 106 18 75V36Z" fill={'url(#'+enamel+')'} stroke={earned ? '#fff1bb' : '#e8edf2'} strokeWidth="2"/>
      <path d="M23 76 48 94 60 100 97 75M24 36 60 16 96 36" fill="none" stroke="#fff" strokeOpacity=".5" strokeWidth="2"/>
    </svg>
    <Icon className="relative size-[42%] text-white drop-shadow-sm" strokeWidth={1.65}/>
  </span>
}
