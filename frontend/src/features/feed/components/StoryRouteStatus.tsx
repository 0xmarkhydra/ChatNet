import { useEffect, useRef } from 'react'
import { ImageOff, X } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Skeleton } from '@/shared/ui/skeleton'

export default function StoryRouteStatus({ state, onClose, onRetry }: {
  state: 'loading' | 'ready' | 'error'
  onClose: () => void
  onRetry: () => void
}) {
  const trUi = useUiTranslation()
  const dialog = useRef<HTMLDivElement>(null)
  const loading = state === 'loading'
  const label = trUi(loading ? 'common.loading' : state === 'error' ? 'feed.storyEditor.loadError' : 'feed.storyEditor.unavailable')
  useEffect(() => {
    const previous = document.activeElement as HTMLElement | null
    dialog.current?.focus({ preventScroll: true })
    return () => previous?.focus({ preventScroll: true })
  }, [])
  const closeClass = 'grid size-control-touch shrink-0 cursor-pointer place-items-center rounded-full border-0 bg-transparent p-0 text-white hover:bg-white/15 focus-visible:outline-2 focus-visible:outline-white'
  return (
    <div ref={dialog} tabIndex={-1} role="dialog" aria-modal="true" aria-label={label}
      data-slot="story-route-status" data-state={state}
      className="fixed inset-0 z-350 overflow-hidden bg-story-viewer-backdrop text-white"
      onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); onClose() } }}
      onMouseDown={event => { if (event.target === event.currentTarget) onClose() }}>
      <div className="pointer-events-none absolute inset-x-0 top-0 z-10 hidden items-center justify-between px-5 py-3 lg:flex">
        <span className="text-xl font-bold tracking-tight text-white">socco.</span>
        <button type="button" className={closeClass + ' pointer-events-auto'} aria-label={trUi('common.close')} onClick={onClose}><X size={28} aria-hidden="true" /></button>
      </div>
      <div className="relative mx-auto flex h-dvh w-full items-center justify-center lg:p-3"
        onMouseDown={event => { if (event.target === event.currentTarget) onClose() }}>
        <section data-slot="story-route-stage" className="relative isolate h-dvh w-full overflow-hidden bg-black lg:h-full lg:w-auto lg:aspect-9/16 lg:max-w-[calc(100vw-112px)] lg:rounded-lg">
          <div className="absolute inset-x-0 top-0 z-3 px-ui-2 pt-ui-3">
            {loading && <Skeleton className="mx-ui-1 h-0.75 rounded-full bg-white/20" />}
            <div className="mt-ui-2 flex items-center gap-ui-2 px-ui-1">
              {loading && <div aria-hidden="true" className="flex min-w-0 flex-1 items-center gap-ui-2">
                <Skeleton className="size-8 shrink-0 rounded-full bg-white/15" />
                <div className="grid gap-ui-1">
                  <Skeleton className="h-3 w-28 bg-white/15" />
                  <Skeleton className="h-2 w-16 bg-white/10" />
                </div>
              </div>}
              {!loading && <span className="flex-1" />}
              <button type="button" className={closeClass + ' lg:hidden'} aria-label={trUi('common.close')} onClick={onClose}><X size={24} aria-hidden="true" /></button>
            </div>
          </div>
          {loading ? (
            <div className="absolute inset-0 grid place-items-center" role="status" aria-busy="true">
              <span className="size-7 rounded-full border-2 border-white/15 border-t-white/70 motion-safe:animate-spin" aria-hidden="true" />
              <span className="sr-only">{label}</span>
            </div>
          ) : (
            <div className="absolute inset-0 flex flex-col items-center justify-center gap-ui-3 px-ui-4 text-center">
              <ImageOff size={28} aria-hidden="true" className="text-white/50" />
              <p role="status" className="m-0 text-ui-body text-white/80">{label}</p>
              {state === 'error' && <Button variant="secondary" onClick={onRetry}>{trUi('common.reload')}</Button>}
            </div>
          )}
        </section>
      </div>
    </div>
  )
}
