import { lazy, Suspense } from 'react'
import { MapPinned } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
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
  return <section className="grid min-w-0 gap-4 rounded-ui-lg border border-border-subtle bg-card p-5">
    <h2 className="m-0 flex items-center gap-3 text-xl font-bold"><MapPinned aria-hidden="true" className="size-10 shrink-0 rounded-ui-md bg-accent p-2 text-primary" />{t('profile.footprint')}</h2>
    {busy ? <div role="status" aria-busy="true" aria-label={t('common.loading')}><div aria-hidden="true" className="aspect-[2.2] rounded-ui-lg bg-accent motion-safe:animate-pulse" /></div>
      : error ? <div role="status" className="grid gap-2"><p>{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={retry}>{t('common.retry')}</Button></div>
      : provinces == null && countries == null ? <p className="text-muted-foreground">{t(data && !data.isOwner && data.visibility !== 'details' ? 'profile.travelDetailsHidden' : 'profile.travelUnavailable')}</p>
      : <>
        {data && <Suspense fallback={<div role="status" aria-label={t('common.loading')} className="aspect-[2/1] rounded-ui-lg bg-accent motion-safe:animate-pulse" />}><ProfileRegionMap data={data} catalog={catalog} /></Suspense>}
        {data?.geographyStatus === 'partial' && <p className="text-sm text-muted-foreground">{t('profile.travelPartial')}</p>}
        {provinces != null && <div><h3 className="text-sm font-semibold">{t('profile.visitedProvinces')}</h3>
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">{provinces.map(item => <li key={item.code} className="rounded-full bg-accent px-3 py-2 text-sm">{provinceNames.get(item.code) ?? item.code}</li>)}</ul>
        </div>}
        {countries != null && <div><h3 className="text-sm font-semibold">{t('profile.visitedCountries')}</h3>
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">{countries.map(item => <li key={item.code} className="rounded-full bg-accent px-3 py-2 text-sm">{/^[A-Z]{2}$/.test(item.code) ? labels.of(item.code) : item.code}</li>)}</ul>
        </div>}
        {!provinces?.length && !countries?.length && <p className="text-muted-foreground">{t('profile.travelEmpty')}</p>}
      </>}
  </section>
}