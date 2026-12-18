import { lazy, Suspense, type ComponentProps } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'

const Page = lazy(() => import('./TravelPassportPage'))
// Development-only previews; production always renders the real data surface.
const V7Preview = import.meta.env.DEV ? lazy(() => import('./preview/Preview')) : null
const DemoPage = import.meta.env.DEV ? lazy(() => import('../../../../footprint-v3/TravelPageDemo')) : null

export default function TravelPageSlot(props: ComponentProps<typeof Page>) {
  const t = useUiTranslation()
  const [params] = useSearchParams()
  const demo = params.get('demo')
  const showV7 = demo === '1'
  return (
    <div className="box-border flex w-full min-h-0 min-w-0 flex-1 flex-col self-stretch app-desktop:[&>main>div>div]:ml-0 app-desktop:[&>main>div>div]:max-w-none app-desktop:[&>main>div>div]:px-2">
      <Suspense fallback={<div className="m-4 h-64 rounded-ui-lg bg-muted motion-safe:animate-pulse" role="status" aria-label={t('common.loading')} />}>
        {V7Preview && showV7 ? <V7Preview /> :
          DemoPage && demo === '3' ? <DemoPage key={props.username} username={props.username} /> :
          <Page {...props} />}
      </Suspense>
    </div>
  )
}
