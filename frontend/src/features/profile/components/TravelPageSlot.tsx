import { lazy, Suspense, type ComponentProps } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
const Page = lazy(()=>import('./TravelPassportPage'))
// Compile-time development guard: no fixture module is loaded in a production build.
const DemoPage = import.meta.env.DEV ? lazy(()=>import('../../../../footprint-v3/TravelPageDemo')) : null
export default function TravelPageSlot(props:ComponentProps<typeof Page>) {
 const t=useUiTranslation()
 const [params]=useSearchParams()
 return <Suspense fallback={<div className="m-4 h-64 rounded-ui-lg bg-muted motion-safe:animate-pulse" role="status" aria-label={t('common.loading')}/>} >{DemoPage&&params.get('demo')==='1'?<DemoPage key={props.username} username={props.username}/>:<Page {...props}/>}</Suspense>
}
