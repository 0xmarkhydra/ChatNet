import { useUiTranslation } from '@/shared/i18n/locale'
import { useCallback, useContext, useEffect, useLayoutEffect, useRef, useState, type PointerEvent, type ReactNode } from 'react'
import { useDragToDismiss } from '../hooks/useDragToDismiss'
import { createPortal } from 'react-dom'
import * as DialogPrimitive from '@radix-ui/react-dialog'
import { ModalPortalContext } from './modalPortalContext'
import { ChevronLeft, ChevronRight, ArrowLeft, ArrowRight, ExternalLink, X } from 'lucide-react'
import type { MediaAttachment } from '../utils/media'
import './media-viewer.css'
import ImageDownloadButton from './ImageDownloadButton'
import MediaVideo from './MediaVideo'

type PreviewMedia = MediaAttachment & { url: string }

function MediaViewerDisplay({ item, fullscreen = false }: { item: PreviewMedia; fullscreen?: boolean }) {
  const trUi = useUiTranslation()

  const [failed, setFailed] = useState(false)
  return failed ? (
    <p role="alert" className={fullscreen ? "text-sm text-white" : "media-viewer-error"}>{trUi("common.ui.mediaFailed")}</p>
  ) : item.kind === 'video' ? (
    <MediaVideo customControls={fullscreen} className={fullscreen ? "max-h-full max-w-full object-contain" : undefined} src={item.url} name={item.name || trUi("common.ui.attachment")} autoPlay onError={() => setFailed(true)} />
  ) : (
    <img draggable={false} className={fullscreen ? "media-viewer-full-image block select-none object-contain" : undefined} src={item.url} alt={item.name || trUi("common.ui.attachedPhoto")} onError={() => setFailed(true)} />
  )
}

export default function MediaViewer({
  items, activeIndex, onChange, onClose, variant = 'default', modal = false, renderCaption,
}: {
  variant?: 'default' | 'fullscreen'
  modal?: boolean
  renderCaption?: (index: number) => ReactNode
  items: PreviewMedia[]
  activeIndex: number
  onChange: (index: number) => void
  onClose: () => void
}) {
  const trUi = useUiTranslation()

  const portalContainer = useContext(ModalPortalContext)
  const item = items[activeIndex]
  const hasActiveItem = Boolean(item)
  const closeButton = useRef<HTMLButtonElement>(null)
  const [dialog, setDialog] = useState<HTMLDivElement | null>(null)
  const [viewport, setViewport] = useState<HTMLDivElement | null>(null)
  const launchFocus = useRef<HTMLElement | null>(null)
  const initialIndex = useRef(activeIndex)
  const currentSlide = useRef({ activeIndex, onChange })
  const gesture = useRef<{ id: number; x: number; left: number } | null>(null)
  const [dragging, setDragging] = useState(false)
  const suppressClick = useRef(false)
  const [captionMoving, setCaptionMoving] = useState(false)
  const captionTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const hasCaption = Boolean(renderCaption)
  const [chromeActive, setChromeActive] = useState(false)
  const chromeTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)

  useEffect(() => () => {
    clearTimeout(captionTimer.current)
    clearTimeout(chromeTimer.current)
  }, [])
  const revealChrome = useCallback(() => {
    if (!hasCaption || variant !== 'fullscreen') return
    setChromeActive(true)
    clearTimeout(chromeTimer.current)
    chromeTimer.current = setTimeout(() => setChromeActive(false), 1800)
  }, [hasCaption, variant])
  const deferCaption = useCallback(() => {
    if (!hasCaption) return
    setCaptionMoving(true)
    clearTimeout(captionTimer.current)
    captionTimer.current = setTimeout(() => setCaptionMoving(false), 160)
  }, [hasCaption])

  const { dismissOffset, dismissHeight, dismissAnimating, updateDismiss, settleDismiss } = useDragToDismiss(dialog, variant === 'fullscreen' && hasActiveItem, onClose)
  const touchDismiss = useRef<{ id: number; x: number; y: number; axis: 'x' | 'y' | null } | null>(null)

  useLayoutEffect(() => {
    currentSlide.current = { activeIndex, onChange }
  }, [activeIndex, onChange])

  useLayoutEffect(() => {
    if (variant !== 'fullscreen' || !viewport || !hasActiveItem) return
    viewport.scrollTo({ left: initialIndex.current * viewport.clientWidth, behavior: 'instant' })
    let width = viewport.clientWidth
    const resize = typeof ResizeObserver === 'undefined' ? undefined : new ResizeObserver(() => {
      if (viewport.clientWidth === width) return
      width = viewport.clientWidth
      viewport.scrollTo({ left: currentSlide.current.activeIndex * width, behavior: 'instant' })
    })
    resize?.observe(viewport)
    return () => resize?.disconnect()
  }, [variant, hasActiveItem, viewport])

  const navigate = useCallback((index: number) => {
    if (index < 0 || index >= items.length) return
    if (variant !== 'fullscreen' || !viewport) {
      onChange(index)
      return
    }
    deferCaption()
    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    viewport.scrollTo({ left: index * viewport.clientWidth, behavior: reducedMotion ? 'instant' : 'smooth' })
  }, [items.length, variant, viewport, onChange, deferCaption])

  function syncSlide() {
    if (!viewport?.clientWidth) return
    deferCaption()
    const index = Math.max(0, Math.min(items.length - 1, Math.round(viewport.scrollLeft / viewport.clientWidth)))
    if (index !== currentSlide.current.activeIndex) {
      currentSlide.current = { ...currentSlide.current, activeIndex: index }
      currentSlide.current.onChange(index)
    }
  }

  // Native scroll snap handles touch and trackpad. Pointer dragging is only
  // needed for a mouse; do not intercept native touch gestures.
  function startSwipe(event: PointerEvent<HTMLDivElement>) {
    if (event.pointerType === 'touch' && event.isPrimary && !(event.target instanceof Element && event.target.closest('video,button,a,input'))) {
      touchDismiss.current = { id: event.pointerId, x: event.clientX, y: event.clientY, axis: null }
      suppressClick.current = false
      return
    }
    if (event.pointerType !== 'mouse' || event.button !== 0 || (event.target instanceof Element && event.target.closest('video,button,a,input'))) return
    gesture.current = { id: event.pointerId, x: event.clientX, left: event.currentTarget.scrollLeft }
    suppressClick.current = false
  }
  function moveSwipe(event: PointerEvent<HTMLDivElement>) {
    const touch = touchDismiss.current
    if (touch?.id === event.pointerId) {
      const dx = event.clientX - touch.x
      const dy = event.clientY - touch.y
      if (!touch.axis && Math.max(Math.abs(dx), Math.abs(dy)) > 8) touch.axis = Math.abs(dy) > Math.abs(dx) * 1.3 ? 'y' : 'x'
      if (touch.axis === 'x') deferCaption()
      if (touch.axis === 'y') {
        suppressClick.current = true
        updateDismiss(dy, dialog?.clientHeight || window.innerHeight)
      }
      return
    }
    const start = gesture.current
    if (!start || start.id !== event.pointerId || event.buttons !== 1) return
    const dx = event.clientX - start.x
    if (!suppressClick.current && Math.abs(dx) < 8) return
    event.currentTarget.setPointerCapture(event.pointerId)
    suppressClick.current = true
    setDragging(true)
    deferCaption()
    event.currentTarget.scrollLeft = start.left - dx
  }
  function finishSwipe(event: PointerEvent<HTMLDivElement>) {
    if (touchDismiss.current?.id === event.pointerId) {
      touchDismiss.current = null
      if (event.type === 'pointercancel') updateDismiss(0, dialog?.clientHeight || window.innerHeight)
      else settleDismiss(dialog?.clientHeight || window.innerHeight)
      return
    }
    if (gesture.current?.id !== event.pointerId) return
    gesture.current = null
    setDragging(false)
    const viewport = event.currentTarget
    navigate(Math.round(viewport.scrollLeft / viewport.clientWidth))
  }
  useEffect(() => {
    if (!hasActiveItem || !dialog) return
    launchFocus.current = document.activeElement instanceof HTMLElement ? document.activeElement : null
    const oldOverflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    closeButton.current?.focus()
    return () => {
      document.body.style.overflow = oldOverflow
      if (!modal) launchFocus.current?.focus({ preventScroll: true })
    }
  }, [dialog, hasActiveItem, modal])

  useEffect(() => {
    if (!hasActiveItem) return
    function onKeyDown(event: KeyboardEvent) {
      if (event.key === 'Tab' || event.key === 'ArrowLeft' || event.key === 'ArrowRight') revealChrome()
      if (event.key === 'Tab') {
        const focusable = dialog?.querySelectorAll<HTMLElement>('a[href], button:not(:disabled), input:not(:disabled), video[controls], audio[controls]')
        if (!focusable?.length) return
        const first = focusable[0]
        const last = focusable[focusable.length - 1]
        if (event.shiftKey && (document.activeElement === first || !dialog?.contains(document.activeElement))) {
          event.preventDefault()
          last.focus()
        } else if (!event.shiftKey && (document.activeElement === last || !dialog?.contains(document.activeElement))) {
          event.preventDefault()
          first.focus()
        }
      } else if (event.key === 'Escape') {
        event.preventDefault()
        event.stopImmediatePropagation()
        onClose()
      } else if ((event.target instanceof HTMLMediaElement || event.target instanceof HTMLInputElement)) {
        // Let native video/audio controls use arrow keys for seeking and volume.
        return
      } else if (event.key === 'ArrowLeft' && activeIndex > 0) {
        event.preventDefault()
        event.stopImmediatePropagation()
        navigate(activeIndex - 1)
      } else if (event.key === 'ArrowRight' && activeIndex + 1 < items.length) {
        event.preventDefault()
        event.stopImmediatePropagation()
        navigate(activeIndex + 1)
      }
    }
    window.addEventListener('keydown', onKeyDown, true)
    return () => window.removeEventListener('keydown', onKeyDown, true)
  }, [activeIndex, dialog, hasActiveItem, items.length, navigate, onClose, revealChrome])

  if (!item) return null

  if (variant === 'fullscreen') {
    const chromeHidden = hasCaption && (!chromeActive || dragging || dismissOffset > 0)
    const captionHidden = chromeHidden || captionMoving
    const arrowVisibility = hasCaption
      ? `transition-opacity ease-out duration-200 motion-reduce:transition-none focus-visible:opacity-100 focus-visible:pointer-events-auto ${chromeHidden ? 'pointer-events-none opacity-0' : 'opacity-100'}`
      : ''
    const fullscreen = <div ref={setDialog} role="dialog" aria-modal="true" aria-label={trUi("common.ui.viewMedia")}
      className="media-viewer-fullscreen pointer-events-auto fixed inset-0 flex h-dvh w-full items-center justify-center overflow-hidden overscroll-none text-white transition-[opacity,scale] duration-250 ease-out starting:scale-[0.97] starting:opacity-0 motion-reduce:transition-none"
      style={{ backgroundColor: `rgba(0,0,0,${1 - Math.min(1, dismissOffset / (dismissHeight * 0.75))})`, transitionProperty: dismissAnimating ? 'background-color, opacity, scale' : undefined }}
      onPointerEnter={revealChrome} onPointerMove={revealChrome} onPointerDown={revealChrome}
      onClick={event => { event.stopPropagation(); if (event.target === event.currentTarget) onClose() }}>
      {modal && <DialogPrimitive.Title className="sr-only">{trUi("common.ui.viewMedia")}</DialogPrimitive.Title>}
      <button ref={closeButton} type="button" aria-label={trUi("common.ui.closeMediaViewer")} onClick={onClose}
        className="absolute left-4 top-[max(16px,env(safe-area-inset-top))] z-10 grid size-11 place-items-center media-viewer-full-control focus-visible:outline-white"><X size={20} aria-hidden="true" /></button>
      {activeIndex > 0 && <button type="button" aria-label={trUi("common.ui.previousPhoto")} onClick={() => navigate(activeIndex - 1)}
        className={`absolute left-4 top-1/2 z-10 grid size-11 -translate-y-1/2 place-items-center media-viewer-full-control ${arrowVisibility}`}><ArrowLeft size={20} aria-hidden="true" /></button>}
      <div ref={setViewport}
        className={`relative flex h-full w-full min-w-0 overflow-x-auto overflow-y-hidden overscroll-none touch-pan-x select-none [scrollbar-width:none] [&::-webkit-scrollbar]:hidden ${dragging ? 'snap-none' : 'snap-x snap-mandatory'}`}
        style={{ transform: `translate3d(0,${dismissOffset}px,0) scale(${1 - Math.min(0.18, dismissOffset / 1800)})`, opacity: 1 - Math.min(1, dismissOffset / (dismissHeight * 0.85)), transition: dismissAnimating ? 'transform 260ms ease-out, opacity 260ms ease-out' : undefined }}
        onScroll={syncSlide}
        onPointerDown={startSwipe} onPointerMove={moveSwipe} onPointerUp={finishSwipe}
        onPointerCancel={finishSwipe} onLostPointerCapture={finishSwipe}
        onClick={event => { if (suppressClick.current) { suppressClick.current = false; return }; if (event.target instanceof HTMLElement && event.target.dataset.slot === 'media-slide') onClose() }}>
        {items.map((media, index) => <div key={`${index}:${media.storageRef || media.url}`} data-slot="media-slide"
          aria-hidden={index !== activeIndex} className={`flex h-full w-full min-w-0 shrink-0 snap-center snap-always items-center justify-center overflow-hidden app-desktop:px-16 ${renderCaption && media.kind === 'video' ? 'pb-24' : ''}`}>
          {(media.kind !== 'video' || index === activeIndex) && <MediaViewerDisplay key={media.url} item={media} fullscreen />}
        </div>)}
      </div>
      {renderCaption && <div data-slot="media-caption" aria-hidden={captionHidden}
        className={`pointer-events-none absolute inset-x-0 bottom-0 z-10 bg-linear-to-t from-black/75 to-transparent px-5 pt-12 pb-[max(24px,env(safe-area-inset-bottom))] text-white transition-opacity ease-out motion-reduce:transition-none app-desktop:px-8 ${captionHidden ? 'opacity-0 duration-100' : 'opacity-100 duration-300'}`}>
        {renderCaption(activeIndex)}
      </div>}
      {activeIndex + 1 < items.length && <button type="button" aria-label={trUi("common.ui.nextPhoto")} onClick={() => navigate(activeIndex + 1)}
        className={`absolute right-4 top-1/2 z-10 grid size-11 -translate-y-1/2 place-items-center media-viewer-full-control ${arrowVisibility}`}><ArrowRight size={20} aria-hidden="true" /></button>}
    </div>

    if (!modal) return createPortal(fullscreen, portalContainer ?? document.body)
    return <DialogPrimitive.Root open onOpenChange={open => { if (!open) onClose() }}>
      <DialogPrimitive.Portal container={portalContainer ?? undefined}>
        <DialogPrimitive.Content asChild aria-describedby={undefined}
          onOpenAutoFocus={event => event.preventDefault()}
          onCloseAutoFocus={event => { event.preventDefault(); launchFocus.current?.focus({ preventScroll: true }) }}>
          {fullscreen}
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  }

  return createPortal(
    <div
      className="media-viewer-backdrop"
      ref={setDialog}
      role="dialog"
      aria-modal="true"
      aria-label={trUi("common.ui.viewMedia")}
      onClick={(event) => event.stopPropagation()}
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) onClose()
      }}
    >
      <div className="media-viewer-panel">
        <header className="media-viewer-header">
          <div className="media-viewer-heading">
            <strong title={item.name}>{item.name || (item.kind === 'video' ? trUi('common.ui.video') : trUi("common.photos"))}</strong>
            {items.length > 1 && <span>{activeIndex + 1} / {items.length}</span>}
          </div>
          <div className="media-viewer-actions">
            <a href={item.url} target="_blank" rel="noopener noreferrer" aria-label={trUi("common.ui.openOriginalFile")}>
              <ExternalLink size={18} aria-hidden="true" />
              <span>{trUi("common.ui.openOriginal")}</span>
            </a>
            {item.kind === 'image' && <ImageDownloadButton key={item.url} image={item} />}
            <button ref={closeButton} type="button" onClick={onClose} aria-label={trUi("common.ui.closeMediaViewer")}>
              <X size={22} aria-hidden="true" />
            </button>
          </div>
        </header>
        <div className="media-viewer-content">
          {items.length > 1 && activeIndex > 0 && (
            <button type="button" className="media-viewer-nav previous"
              aria-label={trUi("common.ui.previousPhoto")} onClick={() => navigate(activeIndex - 1)}>
              <ChevronLeft size={27} aria-hidden="true" />
            </button>
          )}
          <MediaViewerDisplay key={`${activeIndex}:${item.url}`} item={item} />
          {items.length > 1 && activeIndex < items.length - 1 && (
            <button type="button" className="media-viewer-nav next"
              aria-label={trUi("common.ui.nextPhoto")} onClick={() => navigate(activeIndex + 1)}>
              <ChevronRight size={27} aria-hidden="true" />
            </button>
          )}
        </div>
        {renderCaption && <div data-slot="media-caption" className="shrink-0 px-3 pt-3 text-white">{renderCaption(activeIndex)}</div>}
      </div>
    </div>,
    portalContainer ?? document.body,
  )
}
