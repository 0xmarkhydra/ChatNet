import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'

export default function StoryRouteStatus({ state, onClose, onRetry }: {
  state: 'loading' | 'ready' | 'error'
  onClose: () => void
  onRetry: () => void
}) {
  const trUi = useUiTranslation()
  return (
    <div role="dialog" aria-modal="true" aria-label={trUi('feed.storyEditor.unavailable')} className="fixed inset-0 z-350 grid place-items-center bg-black/80 text-white">
      <div className="grid gap-4 rounded-xl bg-story-surface p-6 text-center">
        <p role="status">{trUi(state === 'loading' ? 'common.loading' : state === 'error' ? 'feed.storyEditor.loadError' : 'feed.storyEditor.unavailable')}</p>
        {state === 'error' && <Button onClick={onRetry}>{trUi('common.reload')}</Button>}
        <Button variant="secondary" onClick={onClose}>{trUi('common.close')}</Button>
      </div>
    </div>
  )
}
