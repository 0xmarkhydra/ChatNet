import { useState } from 'react'
import { Maximize2 } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { cn } from '@/shared/lib/utils'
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
  const date = selectedDate && !Number.isNaN(selectedDate.getTime()) ? formatUiDate(selectedDate, locale, { dateStyle: 'medium', timeZone: 'UTC' }) : null
  if (!matchingVersion || visits == null) return <p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t('profile.travelMapUnavailable')}</p>

  const modes = <div className="flex min-w-0 flex-wrap gap-ui-1 rounded-ui-md bg-muted p-ui-1" role="group" aria-label={t('profile.footprint')}>
    {(['vietnam', 'world'] as const).map(item => <Button type="button" key={item} size="sm" variant={active === item ? 'default' : 'ghost'} className="max-sm:min-h-control-touch" aria-pressed={active === item} disabled={(item === 'vietnam' ? data.provinces : data.countries) == null} onClick={() => { setMode(item); setSelected(null) }}>{t(item === 'vietnam' ? 'profile.travelMapVietnam' : 'profile.travelMapWorld')}</Button>)}
  </div>
  const map = (expanded: boolean) => <div className="overflow-hidden rounded-ui-lg border border-solid border-border-subtle bg-accent">
    <svg role="img" aria-label={t('profile.footprint')} viewBox={active === 'vietnam' ? boundaries.vietnamViewBox : '0 0 360 180'} className={cn('block w-full', active === 'vietnam' ? (expanded ? 'aspect-square max-h-[62dvh]' : 'aspect-square max-h-80') : 'aspect-[2/1]')}>
      {boundaries[active].map(({ code, path }) => <path key={code} d={path} fillRule="evenodd" vectorEffect="non-scaling-stroke" data-geography-code={code} data-visited={visited.has(code) ? 'true' : 'false'} className={cn('stroke-card stroke-1', visited.has(code) ? 'cursor-pointer fill-primary hover:fill-primary/80' : 'fill-primary/20', selected === code && visited.has(code) && 'stroke-foreground stroke-2')} onClick={visited.has(code) ? () => setSelected(code) : undefined}>
        <title>{label(code)}</title>
      </path>)}
    </svg>
  </div>
  const legend = <div className="flex flex-wrap items-center gap-x-ui-4 gap-y-ui-2 text-ui-label text-muted-foreground">
    <span className="inline-flex items-center gap-ui-2"><span className="size-2.5 rounded-full bg-primary" aria-hidden="true" />{t('profile.travelMapVisited')}</span>
    <span className="inline-flex items-center gap-ui-2"><span className="size-2.5 rounded-full border border-solid border-primary/20 bg-primary/20" aria-hidden="true" />{t('profile.travelMapNotRecorded')}</span>
  </div>
  const visitDetails = <>
    {visits.length > 0 && <div className="flex flex-wrap gap-ui-2" role="group" aria-label={t('profile.travelMapVisited')}>
      {visits.map(item => <Button key={item.code} size="sm" variant={selected === item.code ? 'default' : 'outline'} className="max-w-full whitespace-normal wrap-anywhere max-sm:min-h-control-touch" aria-pressed={selected === item.code} onClick={() => setSelected(item.code)}>{label(item.code)}</Button>)}
    </div>}
    {selectedVisit && <p role="status" className="m-0 rounded-ui-md bg-accent p-ui-3 text-ui-body"><strong>{label(selectedVisit.code)}</strong>{date && <> · {t('profile.travelFirstRecorded', { date })}</>}</p>}
  </>
  const attribution = <>{t('profile.travelMapApproximate')} <a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="underline">GSO / OCHA HDX (CC BY-IGO)</a> · <a href="https://www.naturalearthdata.com/" target="_blank" rel="noreferrer" className="underline">Natural Earth / geo-countries (PDDL)</a>.</>
  return <figure className="m-0 grid min-w-0 gap-ui-3">
    <div className="flex flex-wrap items-center justify-between gap-ui-2">
      {modes}
      <Dialog>
        <DialogTrigger asChild><Button variant="secondary" size="sm" className="max-sm:min-h-control-touch" aria-label={t('common.ui.previewNamed', { v1: t('profile.footprint') })}><Maximize2 aria-hidden="true" className="size-icon-sm" />{t('common.preview')}</Button></DialogTrigger>
        <DialogContent className="max-w-5xl" aria-describedby={undefined}>
          <DialogTitle className="m-0 pe-10">{t('profile.footprint')}</DialogTitle>
          {modes}{map(true)}{legend}{visitDetails}
          <p className="m-0 text-ui-caption leading-relaxed text-muted-foreground">{attribution}</p>
        </DialogContent>
      </Dialog>
    </div>
    {map(false)}
    {legend}
    {visitDetails}
    <figcaption className="text-ui-caption leading-relaxed text-muted-foreground">
      {attribution}
    </figcaption>
  </figure>
}