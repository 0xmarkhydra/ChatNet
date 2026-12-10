import { lazy, Suspense } from 'react'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { Button } from '@/shared/ui/button'

const ProfileRegionMap = lazy(() => import('./ProfileRegionMap'))

export default function ProfileTravelRegions({ passport }: { passport: TravelPassportState }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const { data, catalog, busy, error, retry } = passport
  const provinces = data?.provinces
  const countries = data?.countries
  const labels = new Intl.DisplayNames([locale], { type: 'region', fallback: 'code' })
  const provinceNames = new Map(catalog?.provinces.map(item => [item.code, item.name]))
  const mapFallback = <div role="status" aria-busy="true" aria-label={t('common.loading')}><div aria-hidden="true" className="aspect-[2/1] rounded-ui-lg bg-accent motion-safe:animate-pulse" /></div>
  return <section className="grid min-w-0 gap-ui-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-ui-4 sm:p-ui-6">
    <header className="grid min-w-0 gap-ui-1">
      <h2 className="m-0 text-ui-page font-bold leading-tight text-foreground">{t('profile.footprint')}</h2>
      {(provinces != null || countries != null) && <div className="flex flex-wrap gap-x-ui-4 gap-y-ui-1 text-ui-body text-muted-foreground">
        {provinces != null && <span>{t('profile.visitedProvinces')}: <strong className="font-semibold text-foreground">{formatUiNumber(provinces.length, locale)}</strong></span>}
        {countries != null && <span>{t('profile.visitedCountries')}: <strong className="font-semibold text-foreground">{formatUiNumber(countries.length, locale)}</strong></span>}
      </div>}
    </header>
    {busy && !data ? mapFallback
      : error && !data ? <div role="status" className="grid justify-items-start gap-ui-2 rounded-ui-lg bg-muted p-ui-4"><p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={retry}>{t('common.retry')}</Button></div>
      : provinces == null && countries == null ? <p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t(data && !data.isOwner && data.visibility !== 'details' ? 'profile.travelDetailsHidden' : 'profile.travelUnavailable')}</p>
      : <>
        {data && <Suspense fallback={mapFallback}><ProfileRegionMap data={data} catalog={catalog} /></Suspense>}
        {data?.geographyStatus === 'partial' && <p className="m-0 rounded-ui-md bg-warning/10 p-ui-3 text-ui-body text-foreground">{t('profile.travelPartial')}</p>}
        {provinces != null && provinces.length > 0 && <div className="grid gap-ui-2 border-x-0 border-b-0 border-t border-solid border-border-subtle pt-ui-3"><h3 className="m-0 text-ui-label font-semibold">{t('profile.visitedProvinces')}</h3>
          <ul className="m-0 flex list-none flex-wrap gap-ui-2 p-0">{provinces.map(item => <li key={item.code} className="max-w-full wrap-anywhere rounded-full bg-accent px-ui-3 py-ui-1 text-ui-label text-foreground">{provinceNames.get(item.code) ?? item.code}</li>)}</ul>
        </div>}
        {countries != null && countries.length > 0 && <div className="grid gap-ui-2 border-x-0 border-b-0 border-t border-solid border-border-subtle pt-ui-3"><h3 className="m-0 text-ui-label font-semibold">{t('profile.visitedCountries')}</h3>
          <ul className="m-0 flex list-none flex-wrap gap-ui-2 p-0">{countries.map(item => <li key={item.code} className="max-w-full wrap-anywhere rounded-full bg-accent px-ui-3 py-ui-1 text-ui-label text-foreground">{/^[A-Z]{2}$/.test(item.code) ? labels.of(item.code) : item.code}</li>)}</ul>
        </div>}
        {!provinces?.length && !countries?.length && <p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelEmpty')}</p>}
      </>}
  </section>
}