import { Plane } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ReactNode } from 'react'
import bannerArtwork from './travel-banner-art.webp'

export default function TravelPassportBanner({action,username}:{action:ReactNode;username?:string}) {
  const t=useUiTranslation()
  return <header className="relative isolate flex min-h-[112px] flex-wrap items-center justify-between gap-3 overflow-hidden rounded-t-ui-xl bg-card px-4 py-5 sm:min-h-[124px] sm:px-6">
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 -z-10 overflow-hidden bg-linear-to-r from-card via-sky-100 to-sky-100 dark:via-card dark:to-sky-950">
      <img src={bannerArtwork} alt="" className="absolute bottom-0 right-[15%] hidden h-full w-[66%] object-contain object-right opacity-100 sm:block dark:opacity-35"/>
      <div className="absolute inset-0 bg-linear-to-r from-card from-8% via-transparent via-55% to-sky-50/45 dark:to-card/40"/>
    </div>
    <div className="flex min-w-0 items-center gap-4">
      <span aria-hidden="true" className="grid size-[54px] shrink-0 -rotate-8 place-items-center rounded-ui-sm border-2 border-dashed border-sky-400 bg-sky-50 p-1 shadow-ui-sm sm:size-16">
        <span className="grid size-full place-items-center rounded-sm bg-linear-to-br from-cyan-400 to-sky-700 text-white"><Plane size={30} strokeWidth={2}/></span>
      </span>
      <div className="min-w-0">
        <h1 className="m-0 text-[clamp(27px,3vw,38px)] font-bold leading-tight tracking-tight text-foreground">{t('profile.travelJourney')}</h1>
        {username&&<p className="m-0 mt-1 truncate text-ui-label text-muted-foreground">@{username}</p>}
      </div>
    </div>
    <div className="relative shrink-0 rounded-full bg-card/95 shadow-ui-sm">{action}</div>
  </header>
}