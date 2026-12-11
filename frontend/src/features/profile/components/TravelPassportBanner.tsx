import { Plane, Globe2, Stamp } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ReactNode } from 'react'
import { useId } from 'react'
import TravelCover from './TravelCover'

export default function TravelPassportBanner({action}:{action:ReactNode}){
 const t=useUiTranslation(),id=useId()
 return <header className="relative isolate flex min-h-28 flex-wrap items-center justify-between gap-3 overflow-hidden rounded-t-ui-xl bg-card px-4 py-5 sm:min-h-32 sm:px-6">
  <div aria-hidden="true" className="pointer-events-none absolute inset-0 -z-10 overflow-hidden bg-linear-to-r from-card via-card to-sky-100 dark:to-sky-950">
   <svg className="absolute bottom-0 right-0 h-full w-[70%] opacity-80 dark:opacity-35" viewBox="0 0 700 160" preserveAspectRatio="xMidYMid slice"><defs><linearGradient id={id}><stop stopColor="#d9f4fb" stopOpacity="0"/><stop offset="1" stopColor="#b4e3f6"/></linearGradient></defs><rect width="700" height="160" fill={'url(#'+id+')'}/><circle cx="470" cy="45" r="42" fill="#fff0bd"/><path d="M0 160 120 133 190 92 258 129 350 64 405 102 466 51 556 112 620 75 700 119V160Z" fill="#a8d7c8"/><path d="M0 160 150 155 242 116 315 149 407 96 465 120 535 74 595 123 700 89V160Z" fill="#79bcb0"/><path d="M80 67Q155 22 205 58T332 23" stroke="#419be3" strokeDasharray="6 7" strokeWidth="2" fill="none"/><path d="M20 160 230 150 360 127 440 150 505 119 590 146 700 110V160Z" fill="#469b99" opacity=".65"/></svg>
   <Plane className="absolute right-[48%] top-5 size-6 -rotate-12 text-sky-500"/>
   <div className="absolute -bottom-5 right-[15%] hidden h-28 w-24 -rotate-12 overflow-hidden rounded-ui-sm border-4 border-solid border-white bg-card shadow-ui-md sm:block"><TravelCover destination="Hạ Long" className="size-full"/></div>
   <div className="absolute -bottom-5 right-[8%] hidden h-32 w-24 rotate-12 flex-col items-center gap-2 rounded-ui-sm border-2 border-solid border-blue-400/60 bg-blue-800 p-3 text-amber-200 shadow-ui-md sm:flex"><Globe2 size={32}/><Plane size={20}/><span className="h-px w-10 bg-amber-200/60"/></div>
  </div>
  <div className="flex min-w-0 items-center gap-3"><span aria-hidden="true" className="grid size-14 shrink-0 -rotate-8 place-items-center rounded-ui-md border-2 border-dashed border-sky-500 bg-sky-50 text-sky-600 shadow-ui-sm"><Stamp size={30}/></span><h1 className="m-0 text-ui-display font-bold tracking-tight sm:text-[30px]">{t('profile.travelJourney')}</h1></div>
  <div className="relative shrink-0">{action}</div>
 </header>
}
