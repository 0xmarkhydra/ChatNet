import { Plane } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ReactNode } from 'react'

export default function TravelPassportBanner({action,username}:{action:ReactNode;username?:string}) {
  const t=useUiTranslation()
  return <header className="relative isolate flex min-h-28 flex-wrap items-center justify-between gap-3 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card px-4 py-5 shadow-ui-sm sm:min-h-31 sm:px-6">
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 -z-10 overflow-hidden bg-linear-to-r from-indigo-50/90 via-card to-violet-50/80 dark:from-indigo-950/55 dark:via-card dark:to-violet-950/45" />
    <div className="flex min-w-0 items-center gap-4">
      <span aria-hidden="true" className="grid size-13.5 shrink-0 -rotate-6 place-items-center rounded-ui-md border-2 border-dashed border-primary/40 bg-primary/10 p-1 shadow-ui-sm sm:size-16">
        <span className="grid size-full place-items-center rounded-ui-sm bg-linear-to-br from-indigo-500 to-violet-600 text-white"><Plane size={28} strokeWidth={2}/></span>
      </span>
      <div className="min-w-0">
        <h1 className="m-0 text-[clamp(26px,3vw,36px)] font-bold leading-tight tracking-tight text-foreground">{t('profile.travelJourney')}</h1>
        {username&&<p className="m-0 mt-1 truncate text-ui-label text-muted-foreground">@{username}</p>}
      </div>
    </div>
    <div className="relative shrink-0">{action}</div>
  </header>
}