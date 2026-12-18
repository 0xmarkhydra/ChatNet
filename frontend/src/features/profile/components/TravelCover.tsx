import { useState } from 'react'
import { ImageIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'

export default function TravelCover({ className = '', src }: { destination?: string; className?: string; src?: string }) {
  const [failed, setFailed] = useState('')
  if (src && src !== failed) {
    return <img src={src} alt="" loading="lazy" decoding="async" onError={() => setFailed(src)}
      className={cn('block object-cover', className)} />
  }
  return <div aria-hidden="true" className={cn('relative isolate grid place-items-center overflow-hidden bg-linear-to-br from-accent via-muted to-primary/20 text-muted-foreground/50', className)}>
    <svg viewBox="0 0 400 240" preserveAspectRatio="xMidYMid slice" className="absolute inset-0 -z-10 size-full text-primary/10" fill="currentColor">
      <circle cx="304" cy="58" r="27" />
      <path d="M0 162L85 73L190 179L277 91L400 182V240H0Z" />
      <path d="M0 208Q75 120 180 170T400 145V240H0Z" />
      <path d="M0 230Q160 165 250 193T400 186V240H0Z" />
    </svg>
    <ImageIcon size={28} strokeWidth={1.5} />
  </div>
}
