import { useState } from 'react'
import { Compass, Landmark, MapPin } from 'lucide-react'
import type { Place } from '@/shared/api/places'

type Credit = { author: string; license: string; terms: string; source: string }
// Unmodified Commons thumbnails from the P18 claims of these exact Wikidata entities.
const credits = new Map(Object.entries<Credit>({
  'wd-Q1134533': { author: 'Lilli Ann', license: 'Public domain', terms: 'https://commons.wikimedia.org/wiki/File:Turtle_Tower_c2006.jpg', source: 'https://commons.wikimedia.org/wiki/File:Turtle_Tower_c2006.jpg' },
  'wd-Q10752403': { author: 'trungydang', license: 'CC BY 3.0', terms: 'https://creativecommons.org/licenses/by/3.0', source: 'https://commons.wikimedia.org/wiki/File:C%E1%BA%A7u_th%C3%AA_h%C3%BAc_H%C3%A0_n%E1%BB%99i_vietnam_-_panoramio.jpg' },
  'wd-Q3232879': { author: 'MrTMan from Jyväskylä, Finland', license: 'CC BY-SA 2.0', terms: 'https://creativecommons.org/licenses/by-sa/2.0', source: 'https://commons.wikimedia.org/wiki/File:Ben_Thanh_market_in_Vietnam_(340932410).jpg' },
  'wd-Q25281': { author: 'Roy Kim', license: 'CC BY 2.0', terms: 'https://creativecommons.org/licenses/by/2.0', source: 'https://commons.wikimedia.org/wiki/File:Dalat_market,_Vietnam.jpg' },
  'wd-Q10748819': { author: 'DHN', license: 'CC BY-SA 3.0', terms: 'https://creativecommons.org/licenses/by-sa/3.0', source: 'https://commons.wikimedia.org/wiki/File:Ch%E1%BB%A3_%C4%90%C3%A0_L%E1%BA%A1t_to%C3%A0n_c%E1%BA%A3nh.jpg' },
  'wd-Q7395483': { author: 'ChieuTimViet', license: 'CC BY 3.0', terms: 'https://creativecommons.org/licenses/by/3.0', source: 'https://commons.wikimedia.org/wiki/File:%C4%90%E1%BB%89nh_sapa_t%E1%BA%A1i_th%C3%A1p_viba_s%C6%B0%C6%A1ng_m%C3%B9_-_panoramio.jpg' },
  'wd-Q190128': { author: 'Thomas Hirsch / User:Ravn', license: 'CC BY-SA 3.0', terms: 'https://creativecommons.org/licenses/by-sa/3.0/', source: 'https://commons.wikimedia.org/wiki/File:Halong_Bay_in_Vietnam.jpg' },
  'wd-Q146695': { author: 'Trantuonglam', license: 'CC BY-SA 4.0', terms: 'https://creativecommons.org/licenses/by-sa/4.0', source: 'https://commons.wikimedia.org/wiki/File:Bai-sao-phu-quoc-tuonglamphotos.jpg' },
  'wd-Q135786568': { author: 'cloud.shepherd', license: 'CC BY 2.0', terms: 'https://creativecommons.org/licenses/by/2.0', source: 'https://commons.wikimedia.org/wiki/File:ThapRua.jpg' },
  'wd-Q25418139': { author: 'Ryan Milani', license: 'CC BY-SA 2.0', terms: 'https://creativecommons.org/licenses/by-sa/2.0', source: 'https://commons.wikimedia.org/wiki/File:Boat_by_the_water_-_Hoi_An_(16922189291).jpg' },
}))
const symbols = { province: Landmark, area: Compass, poi: MapPin }

function communityCover(place: Place) {
  const url = place.coverUrl
  return typeof url === 'string' && /^https?:\/\//i.test(url) ? url : ''
}

export function hasPlacePhoto(place: Place) {
  return credits.has(place.id) || !!communityCover(place)
}

export default function PlacePhoto({ place, priority = false }: { place: Place; priority?: boolean }) {
  const credit = credits.get(place.id)
  const [failed, setFailed] = useState<string[]>([])
  const Icon = symbols[place.kind]
  const verified = credit ? '/places/' + place.id.slice(3) + '.jpg' : ''
  const src = verified && !failed.includes(verified) ? verified : communityCover(place)
  if (!src || failed.includes(src)) return <span aria-hidden="true" className="grid size-full place-items-center bg-linear-to-br from-secondary via-accent to-primary/20 text-primary">
    <Icon size={32} strokeWidth={1.5} />
  </span>
  return <img className="block size-full object-cover motion-safe:transition-transform motion-safe:duration-300 motion-safe:group-hover:scale-105"
    alt="" loading={priority ? 'eager' : 'lazy'} decoding="async"
    data-verified={src === verified || undefined} src={src} referrerPolicy="no-referrer" onError={() => setFailed(old => [...old,src])} />
}

export function PhotoCredit({ id }: { id: string }) {
  const credit = credits.get(id)
  return credit && <span className="hidden group-has-[[data-verified]]/photo:flex flex-wrap gap-1 text-ui-caption text-muted-foreground">
    <a href={credit.source} className="text-inherit no-underline hover:underline" target="_blank" rel="noreferrer">{credit.author}</a> ·
    <a href={credit.terms} className="text-inherit no-underline hover:underline" target="_blank" rel="noreferrer">{credit.license}</a>
  </span>
}
