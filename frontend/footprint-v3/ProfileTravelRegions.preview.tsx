import { lazy, Suspense } from 'react'
import { ArrowUpRight } from 'lucide-react'
import { Link } from 'react-router-dom'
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
  const mapFallback = <div role="status" aria-busy="true" aria-label={t('common.loading')}><div aria-hidden="true" className="h-[390px] sm:h-[440px] rounded-ui-lg bg-muted motion-safe:animate-pulse" /></div>
  return <section className="grid min-w-0 gap-ui-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-ui-4 sm:p-ui-6">
    {data?.isOwner && <div className="flex items-center justify-between gap-2"><span className="rounded-ui-sm bg-accent px-2 py-1 text-ui-caption font-semibold text-primary">DEMO · FakeAPI</span><Link to="/profile/travel-passport" className="inline-flex items-center gap-1 text-ui-label font-semibold text-primary no-underline hover:underline">{locale.startsWith('vi')?'Xem hành trình':'View journey'}<ArrowUpRight size={15}/></Link></div>}
    <header className="flex min-w-0 flex-wrap items-center justify-between gap-ui-3">
      <h2 className="m-0 text-ui-page font-bold leading-tight text-foreground">{t('profile.footprint')}</h2>
      {(provinces != null || countries != null) && <div className="flex flex-wrap gap-x-ui-4 gap-y-ui-2 text-ui-caption text-muted-foreground">
        {provinces != null && <span><strong className="block text-ui-display leading-tight font-bold tabular-nums text-foreground">{formatUiNumber(provinces.length, locale)}</strong>{t('profile.visitedProvinces')}</span>}
        {countries != null && <span><strong className="block text-ui-display leading-tight font-bold tabular-nums text-foreground">{formatUiNumber(countries.length, locale)}</strong>{t('profile.visitedCountries')}</span>}
      </div>}
    </header>
    {busy && !data ? mapFallback
      : error && !data ? <div role="status" className="grid justify-items-start gap-ui-2 rounded-ui-lg bg-muted p-ui-4"><p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p><Button variant="outline" onClick={retry}>{t('common.retry')}</Button></div>
      : provinces == null && countries == null ? <p className="m-0 rounded-ui-lg bg-muted p-ui-4 text-ui-body text-muted-foreground">{t(data && !data.isOwner && data.visibility !== 'details' ? 'profile.travelDetailsHidden' : 'profile.travelUnavailable')}</p>
      : <>
        {data && <Suspense fallback={mapFallback}><ProfileRegionMap data={data} catalog={catalog} /></Suspense>}
        {data?.geographyStatus === 'partial' && <p className="m-0 rounded-ui-md bg-warning/10 p-ui-3 text-ui-body text-foreground">{t('profile.travelPartial')}</p>}
        {!provinces?.length && !countries?.length && <p className="m-0 text-ui-body text-muted-foreground">{t('profile.travelEmpty')}</p>}
      </>}
  </section>
}