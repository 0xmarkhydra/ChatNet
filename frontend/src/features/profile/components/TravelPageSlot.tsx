import { lazy, Suspense, type ComponentProps } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
const Page = lazy(()=>import('./TravelPassportPage'))
export default function TravelPageSlot(props:ComponentProps<typeof Page>) {
 const t=useUiTranslation()
 return <Suspense fallback={<div className="m-4 h-64 rounded-ui-lg bg-muted motion-safe:animate-pulse" role="status" aria-label={t('common.loading')}/>}><Page {...props}/></Suspense>
}
