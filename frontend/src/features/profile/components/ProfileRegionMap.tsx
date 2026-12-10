import { useState } from 'react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import type { TravelPassport, TravelCatalog } from '../api/travelPassport'
import boundaries from '../assets/travel-boundaries.json'

type Mode = 'vietnam' | 'world'
export default function ProfileRegionMap({ data, catalog }: { data: TravelPassport; catalog: TravelCatalog | null }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [mode, setMode] = useState<Mode>(() => data.provinces != null ? 'vietnam' : 'world')
  const [selected, setSelected] = useState<string | null>(null)
  const active = mode === 'vietnam' && data.provinces == null ? 'world' : mode === 'world' && data.countries == null ? 'vietnam' : mode
  const visits = active === 'vietnam' ? data.provinces : data.countries
  const matchingVersion = data.geographyVersion === boundaries.version && data.catalogVersion === boundaries.catalogVersion
  const names = new Map(catalog?.provinces.map(p => [p.code, p.name]))
  const regionNames = new Intl.DisplayNames([locale], { type: 'region', fallback: 'code' })
  const label = (code: string) => active === 'vietnam' ? names.get(code) ?? code : /^[A-Z]{2}$/.test(code) ? regionNames.of(code) ?? code : code
  const visited = new Set(visits?.map(item => item.code))
  const selectedVisit = visits?.find(item => item.code === selected)
  const selectedDate = selectedVisit ? new Date(selectedVisit.firstVisitedAt) : null
  const date = selectedDate && !Number.isNaN(selectedDate.getTime()) ? new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' }).format(selectedDate) : null
  if (!matchingVersion || visits == null) return <p className="text-sm text-muted-foreground">{t('profile.travelMapUnavailable')}</p>
  return <figure className="m-0 grid min-w-0 gap-3">
    <div className="flex flex-wrap gap-2" role="group" aria-label={t('profile.footprint')}>
      {(['vietnam', 'world'] as const).map(item => <Button type="button" key={item} size="sm" variant={active === item ? 'default' : 'outline'} aria-pressed={active === item} disabled={(item === 'vietnam' ? data.provinces : data.countries) == null} onClick={() => { setMode(item); setSelected(null) }}>{t(item === 'vietnam' ? 'profile.travelMapVietnam' : 'profile.travelMapWorld')}</Button>)}
    </div>
    <div className="overflow-hidden rounded-ui-lg border border-border-subtle bg-sky-50">
      <svg role="img" aria-label={t('profile.footprint')} viewBox={active === 'vietnam' ? boundaries.vietnamViewBox : '0 0 360 180'} className={`block w-full ${active === 'vietnam' ? 'aspect-square max-h-80' : 'aspect-[2/1]'}`}>
        {boundaries[active].map(({ code, path }) => <path key={code} d={path} fillRule="evenodd" vectorEffect="non-scaling-stroke" data-geography-code={code} data-visited={visited.has(code) ? 'true' : 'false'} className={`stroke-white stroke-1 ${visited.has(code) ? 'cursor-pointer fill-indigo-600 hover:fill-indigo-800' : 'fill-slate-200'} ${selected === code && visited.has(code) ? 'fill-indigo-900' : ''}`} onClick={visited.has(code) ? () => setSelected(code) : undefined}>
          <title>{label(code)}</title>
        </path>)}
      </svg>
    </div>
    <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground"><span className="size-3 rounded-sm bg-indigo-600" aria-hidden="true" />{t('profile.travelMapVisited')}<span className="size-3 rounded-sm bg-slate-200" aria-hidden="true" />{t('profile.travelMapNotRecorded')}</div>
    {visits.length > 0 && <div className="flex flex-wrap gap-2" role="group" aria-label={t('profile.travelMapVisited')}>
      {visits.map(item => <Button key={item.code} size="sm" variant={selected === item.code ? 'default' : 'outline'} aria-pressed={selected === item.code} onClick={() => setSelected(item.code)}>{label(item.code)}</Button>)}
    </div>}
    {selectedVisit && <p role="status" className="m-0 rounded-ui-md bg-accent p-3 text-sm"><strong>{label(selectedVisit.code)}</strong>{date && <> · {t('profile.travelFirstRecorded', { date })}</>}</p>}
    <figcaption className="text-xs leading-relaxed text-muted-foreground">
      {t('profile.travelMapApproximate')} <a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="underline">GSO / OCHA HDX (CC BY-IGO)</a> · <a href="https://www.naturalearthdata.com/" target="_blank" rel="noreferrer" className="underline">Natural Earth / geo-countries (PDDL)</a>.
    </figcaption>
  </figure>
}
