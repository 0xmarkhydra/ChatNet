import { useSearchParams } from 'react-router-dom'
import { lazy, Suspense, type ComponentProps } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
const Page = lazy(() => import('./TravelPassportPage'))
const V7Preview = import.meta.env.DEV ? lazy(() => import('./preview/Preview')) : null
export default function TravelPageSlot({
  state,
  load,
  feed,
  ...props
}: Pick<ComponentProps<typeof Page>, 'request' | 'username' | 'sessionKey' | 'posts'> & {
  state: { profilePostsBusy: boolean; profilePostsError: string; profileHasMore: boolean }
  load: (more: boolean, retry?: boolean) => unknown
  feed: {
    setActivePostId: (id: number) => void
    setFeedCheckInOpen: (value: boolean) => void
    setFeedComposerOpen: (value: boolean) => void
  }
}) {
  const t = useUiTranslation()
  const [params] = useSearchParams()
  const showSample = params.get('demo') === '1' || (window.location.port === '5190' && params.get('demo') !== '0')
  return (
    <Suspense
      fallback={
        <div
          className="m-4 h-64 rounded-ui-lg bg-muted motion-safe:animate-pulse"
          role="status"
          aria-label={t('common.loading')}
        />
      }
    >
      {V7Preview && showSample ? (
        <V7Preview />
      ) : (
        <Page
          {...props}
          busy={state.profilePostsBusy}
          error={state.profilePostsError}
          more={state.profileHasMore}
          onRetry={() => void load(false, true)}
          onMore={() => void load(true)}
          onOpen={(post) => feed.setActivePostId(post.id)}
          onCheckIn={() => {
            feed.setFeedCheckInOpen(true)
            feed.setFeedComposerOpen(true)
          }}
        />
      )}
    </Suspense>
  )
}
