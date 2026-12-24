import { useState } from 'react'
import { ImageIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'
import { samplePhoto } from '../utils/samplePhoto'

const TONES = [
  ['from-indigo-500 to-indigo-800', 'from-indigo-700 to-slate-900'],
  ['from-sky-600 to-sky-800', 'from-sky-800 to-slate-900'],
  ['from-teal-600 to-teal-800', 'from-teal-800 to-slate-900'],
  ['from-emerald-600 to-emerald-800', 'from-emerald-800 to-slate-900'],
  ['from-orange-600 to-orange-800', 'from-orange-800 to-slate-900'],
  ['from-rose-500 to-rose-800', 'from-rose-800 to-slate-900'],
  ['from-violet-500 to-violet-800', 'from-violet-800 to-slate-900'],
]

const toneOf = (name: string) => TONES[[...name.toLowerCase()].reduce((sum, c) => sum + c.codePointAt(0)!, 0) % TONES.length]

export default function TravelCover({ destination, className = '', src, dark }: { destination?: string; className?: string; src?: string; dark?: boolean }) {
  const [failed, setFailed] = useState<string[]>([])
  if (src && !failed.includes(src)) {
    return <img src={src} alt="" loading="lazy" decoding="async" onError={() => setFailed(old => [...old, src])}
      className={cn('block object-cover', className)} />
  }
  const name = destination?.trim().normalize('NFC')
  const sample = name ? samplePhoto(name) : undefined
  if (sample && !failed.includes(sample.src)) {
    const credit = `${sample.author} · ${sample.license}`
    return <div className={cn('@container relative overflow-hidden', className)} title={credit}>
      <img src={sample.src} alt="" loading="lazy" decoding="async" referrerPolicy="no-referrer" onError={() => setFailed(old => [...old, sample.src])} className="size-full object-cover" />
      <span className="absolute end-1 bottom-1 hidden max-w-1/2 truncate rounded-ui-sm bg-black/55 px-1.5 text-ui-micro text-white @3xs:block">{credit}</span>
    </div>
  }
  // Dark covers already print the place name on top, so they only take its colour.
  if (name) return <div aria-hidden="true" className={cn('@container relative grid place-items-center overflow-hidden bg-linear-to-br text-white', toneOf(name)[dark ? 1 : 0], className)}>
    {!dark && <>
      <span className="text-ui-section font-bold @3xs:hidden">{[...name][0].toUpperCase()}</span>
      <span className="hidden px-3 text-center text-ui-page font-bold wrap-anywhere @3xs:line-clamp-2">{name}</span>
    </>}
  </div>
  return <div aria-hidden="true" className={cn('relative isolate grid place-items-center overflow-hidden bg-linear-to-br', dark ? 'from-slate-600 via-slate-700 to-slate-900' : 'from-accent via-muted to-primary/20 text-muted-foreground/50', className)}>
    <svg viewBox="0 0 400 240" preserveAspectRatio="xMidYMid slice" className={cn('absolute inset-0 -z-10 size-full', dark ? 'text-white/10' : 'text-primary/10')} fill="currentColor">
      <circle cx="304" cy="58" r="27" />
      <path d="M0 162L85 73L190 179L277 91L400 182V240H0Z" />
      <path d="M0 208Q75 120 180 170T400 145V240H0Z" />
      <path d="M0 230Q160 165 250 193T400 186V240H0Z" />
    </svg>
    {!dark && <ImageIcon size={28} strokeWidth={1.5} />}
  </div>
}
