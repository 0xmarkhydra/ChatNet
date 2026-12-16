import { useState } from 'react'
import { MapPin } from 'lucide-react'
import { placeCover } from '../lib/placeCovers'

export function PlaceCoverImage({id, className = ''}: {id: string; className?: string}) {
  const cover = placeCover(id)
  const [failed, setFailed] = useState<string | null>(null)
  return <div className={`absolute inset-0 overflow-hidden bg-secondary ${className}`} aria-hidden="true">
    {cover && failed !== cover.src
      ? <img src={cover.src} alt="" loading="lazy" decoding="async" referrerPolicy="no-referrer"
          onError={() => setFailed(cover.src)}
          className="size-full object-cover motion-safe:transition-transform motion-safe:duration-300 group-hover:scale-[1.04]" />
      : <div className="grid size-full place-items-center bg-linear-to-br from-primary/20 via-muted to-secondary">
          <MapPin size={42} className="text-primary/50" />
        </div>}
  </div>
}

export function PlaceCoverCredit({id}: {id: string}) {
  const cover = placeCover(id)
  if (!cover) return null
  return <small className="block min-w-0 wrap-anywhere text-xs text-muted-foreground">
    <a className="underline" href={cover.sourceUrl} target="_blank" rel="noreferrer">{cover.author} / Wikimedia Commons</a>
    {' · '}{cover.licenseUrl
      ? <a className="underline" href={cover.licenseUrl} target="_blank" rel="noreferrer">{cover.license}</a>
      : cover.license}
  </small>
}
