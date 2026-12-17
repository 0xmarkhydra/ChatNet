import { lazy, Suspense, type ComponentProps } from 'react'
import { useSearchParams } from 'react-router-dom'
import { JourneyPageSkeleton } from './JourneyLoading'

const Page = lazy(() => import('./TravelPassportPage'))
// Development-only previews; production always renders the real data surface.
const V7Preview = import.meta.env.DEV ? lazy(() => import('./preview/Preview')) : null
const DemoPage = import.meta.env.DEV ? lazy(() => import('../../../../footprint-v3/TravelPageDemo')) : null

export default function TravelPageSlot(props: ComponentProps<typeof Page>) {
  const [params] = useSearchParams()
  const demo = params.get('demo')
  const showV7 = demo === '1'
  return (
    <Suspense fallback={<JourneyPageSkeleton tab={params.get('tab') ?? 'overview'} />}>
      {V7Preview && showV7 ? <V7Preview /> :
        DemoPage && demo === '3' ? <DemoPage key={props.username} username={props.username} /> :
        <Page {...props} />}
    </Suspense>
  )
}
