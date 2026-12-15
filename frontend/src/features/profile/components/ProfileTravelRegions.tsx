import { lazy, Suspense } from 'react'
import { Globe2, MapPin, MapPinned, Route } from 'lucide-react'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { Button } from '@/shared/ui/button'

const ProfileRegionMap = lazy(() => import('./ProfileRegionMap'))

export default function ProfileTravelRegions({ passport, layout }: { passport: TravelPassportState; layout?: 'overview'|'places' }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const { data, catalog, busy, error, retry } = passport
  const provinces = data?.provinces
  const countries = data?.countries
  const provinceCount = data?.provincesVisited
  const countryCount = data?.countriesCount
  const sharedTrips = data && !data.isOwner && data.visibility === 'counts' ? data.tripsCount : null
  const mapFallback = <div role="status" aria-busy="true" aria-label={t('common.loading')}><div aria-hidden="true" className="h-[390px] sm:h-[440px] rounded-ui-lg bg-muted motion-safe:animate-pulse" /></div>
  return <section className="grid min-w-0 content-start gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-3 shadow-ui-sm sm:p-4">
    <header className="flex min-w-0 flex-wrap items-center justify-between gap-ui-3">
      <h2 className="m-0 flex items-center gap-2 text-ui-section font-bold leading-tight text-foreground"><span className="grid size-9 shrink-0 place-items-center rounded-full bg-emerald-50 text-emerald-700 dark:bg-emerald-950 dark:text-emerald-300"><MapPinned size={24}/></span>{t('profile.footprint')}</h2>
      {(provinceCount != null || countryCount != null || sharedTrips != null) && <div className="flex flex-wrap gap-x-ui-4 gap-y-ui-2 text-ui-caption text-muted-foreground">
        {provinceCount != null && <span className="flex items-start gap-2"><MapPin size={20} className="shrink-0 text-success"/><span><strong className="block text-ui-display leading-tight font-bold tabular-nums text-foreground">{formatUiNumber(provinceCount, locale)}</strong>{t('profile.visitedProvinces')}</span></span>}
        {countryCount != null && <span className="flex items-start gap-2 border-s border-border-subtle ps-3"><Globe2 size={20} className="shrink-0 text-info"/><span><strong className="block text-ui-display leading-tight font-bold tabular-nums text-foreground">{formatUiNumber(countryCount, locale)}</strong>{t('profile.visitedCountries')}</span></span>}
        {sharedTrips != null && <span className="flex items-start gap-2 border-s border-border-subtle ps-3"><Route size={20} className="shrink-0 text-primary"/><span><strong className="block text-ui-display leading-tight font-bold tabular-nums text-foreground">{formatUiNumber(sharedTrips, locale)}</strong>{t('profile.sharedTrips')}</span></span>}
      </div>}
    </header>
    {busy && !data ? mapFallback
      : error && !data ? <div role="status" className="grid justify-items-start gap-ui-2 rounded-ui-lg bg-muted p-ui-4"><p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={retry}>{t('common.retry')}</Button></div>
      : provinces == null && countries == null ? <p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t(data && !data.isOwner && data.visibility !== 'details' ? 'profile.travelDetailsHidden' : 'profile.travelUnavailable')}</p>
      : <>
        {data && <Suspense fallback={mapFallback}><ProfileRegionMap data={data} catalog={catalog} layout={layout}/></Suspense>}
        {data?.geographyStatus === 'partial' && <p className="m-0 rounded-ui-md bg-warning/10 p-ui-3 text-ui-body text-foreground">{t('profile.travelPartial')}</p>}
        {!provinces?.length && !countries?.length && <p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelEmpty')}</p>}
      </>}
  </section>
}