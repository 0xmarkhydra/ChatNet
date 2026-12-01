import { useUiTranslation } from '@/shared/i18n/locale'
import { memo, useEffect, useRef, useState, type PointerEvent, type ComponentProps } from 'react'
import type { MediaAttachment } from '../utils/media'
import { formatBytes } from '../utils/format'
import MediaViewer from './MediaViewer'

const previewable = (item: MediaAttachment): item is MediaAttachment & { url: string } =>
  Boolean(item.url) && (item.kind === 'image' || item.kind === 'video')

/** A renewed signed URL describes the same immutable image. Keep the decoded
 * image mounted; retry with the latest authorized URL only if loading fails. */
function StableAttachmentImage({ src, ...props }: ComponentProps<'img'> & { src: string }) {
  const [source, setSource] = useState(src)
  const [failed, setFailed] = useState(false)
  if (failed && source !== src) {
    setSource(src)
    setFailed(false)
  }
  return <img {...props} src={source} onError={event => {
    if (source !== src) setSource(src)
    else setFailed(true)
    props.onError?.(event)
  }} />
}

function MediaAttachmentsView({
  items,
  pending = false,
  deferVideo = false,
  layout = 'grid',
  onRemove,
  onImageClick,
  viewerVariant = 'default',
  controlledPreview,
  retainImageSource = false,
}: {
  items?: MediaAttachment[]
  pending?: boolean
  deferVideo?: boolean
  layout?: 'grid' | 'carousel'
  viewerVariant?: 'default' | 'fullscreen'
  retainImageSource?: boolean
  controlledPreview?: { index: number | null; onChange: (index: number) => void; onClose: () => void }
  onRemove?: (index: number) => void
  onImageClick?: (index: number) => void
}) {
  const trUi = useUiTranslation()

  const [localPreviewIndex, setLocalPreviewIndex] = useState<number | null>(null)
  const previewIndex = controlledPreview ? controlledPreview.index : localPreviewIndex
  const setPreviewIndex = controlledPreview ? controlledPreview.onChange : setLocalPreviewIndex
  const closePreview = controlledPreview ? controlledPreview.onClose : () => setLocalPreviewIndex(null)
  const drag = useRef<{ id: number; x: number; left: number; moved: boolean; samples: { x: number; time: number }[] } | null>(null)
  const suppressClick = useRef(false)
  const glideFrame = useRef<number | null>(null)
  useEffect(() => () => { if (glideFrame.current !== null) cancelAnimationFrame(glideFrame.current) }, [])
  const [dragging, setDragging] = useState(false)
  if (!items?.length) return null
  const previews = items.filter(previewable)
  const carousel = layout === 'carousel' && !pending
  const multiple = items.length > 1
  const draggable = carousel && multiple

  function stopGlide() {
    if (glideFrame.current !== null) cancelAnimationFrame(glideFrame.current)
    glideFrame.current = null
  }

  function glide(element: HTMLDivElement, initialVelocity: number) {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    let velocity = Math.max(-4, Math.min(4, initialVelocity))
    if (Math.abs(velocity) < 0.035) return
    let previous = performance.now()
    let position = element.scrollLeft
    const decay = 0.0055
    const tick = (now: number) => {
      if (!element.isConnected) { glideFrame.current = null; return }
      const dt = Math.min(50, Math.max(0, now - previous))
      previous = now
      const friction = Math.exp(-decay * dt)
      position += velocity * (1 - friction) / decay
      velocity *= friction
      const max = Math.max(0, element.scrollWidth - element.clientWidth)
      position = Math.max(0, Math.min(max, position))
      element.scrollLeft = position
      if (position === 0 || position === max || Math.abs(velocity) < 0.025) {
        glideFrame.current = null
        return
      }
      glideFrame.current = requestAnimationFrame(tick)
    }
    glideFrame.current = requestAnimationFrame(tick)
  }

  function startDrag(event: PointerEvent<HTMLDivElement>) {
    if (!draggable || event.pointerType !== 'mouse' || event.button !== 0) return
    stopGlide()
    suppressClick.current = false
    if (event.target instanceof Element && event.target.closest('video,audio,a,[data-no-drag]')) return
    const element = event.currentTarget
    drag.current = { id: event.pointerId, x: event.clientX, left: element.scrollLeft, moved: false, samples: [{ x: event.clientX, time: performance.now() }] }
  }

  function moveDrag(event: PointerEvent<HTMLDivElement>) {
    const state = drag.current
    if (!state || state.id !== event.pointerId || event.buttons !== 1) return
    const dx = event.clientX - state.x
    if (!state.moved && Math.abs(dx) < 4) return
    if (!state.moved) {
      state.moved = true
      suppressClick.current = true
      event.currentTarget.setPointerCapture(event.pointerId)
      setDragging(true)
    }
    event.preventDefault()
    event.currentTarget.scrollLeft = state.left - dx
    const time = performance.now()
    state.samples.push({ x: event.clientX, time })
    state.samples = state.samples.filter(sample => time - sample.time <= 100)
  }

  function finishDrag(event: PointerEvent<HTMLDivElement>) {
    const state = drag.current
    if (!state || state.id !== event.pointerId) return
    drag.current = null
    if (!state.moved) return
    setDragging(false)
    if (event.type !== 'pointerup') return
    const time = performance.now()
    const last = state.samples.at(-1)
    const first = state.samples.find(sample => time - sample.time <= 100)
    if (!first || !last || time - last.time > 75 || time - first.time < 8) return
    glide(event.currentTarget, (first.x - event.clientX) / (time - first.time))
  }

  const Image = retainImageSource ? StableAttachmentImage : 'img'
  return (
    <>
      <div data-slot={carousel ? 'post-media-carousel' : undefined}
        onPointerDown={draggable ? startDrag : undefined} onPointerMove={draggable ? moveDrag : undefined} onPointerUp={draggable ? finishDrag : undefined}
        onPointerCancel={draggable ? finishDrag : undefined} onLostPointerCapture={draggable ? finishDrag : undefined}
        onWheel={draggable ? stopGlide : undefined}
        onClickCapture={draggable ? event => { if (suppressClick.current) { suppressClick.current = false; event.preventDefault(); event.stopPropagation() } } : undefined}
        className={carousel ? (multiple ? `relative flex w-full min-w-0 max-w-full gap-2 overflow-x-auto overscroll-x-contain snap-none select-none [scrollbar-width:none] [&::-webkit-scrollbar]:hidden ${dragging ? 'cursor-grabbing [&_button]:cursor-grabbing!' : 'cursor-grab [&_button]:cursor-grab'}` : 'flex w-full min-w-0 max-w-full') : `media-attachments ${pending ? 'pending-media' : ''} ${items.length > 1 ? 'media-grid' : ''} media-count-${Math.min(items.length, 4)}`}>
        {items.map((item, index) => (
          <div className={carousel ? (multiple ? "flex h-56 max-w-[85%] shrink-0 overflow-hidden rounded-xl bg-muted app-desktop:h-72" : "min-w-0 max-w-full overflow-hidden rounded-xl") : `media-item media-${item.kind}`} data-attachment-index={index} key={`${item.storageRef}:${index}`}>
            {item.kind === 'image' && item.url ? (
              <button
                type="button"
                className={carousel ? 'block h-full max-w-full border-0 bg-transparent p-0' : onImageClick ? 'media-image-button open-post' : 'media-image-button'}
                aria-label={onImageClick ? trUi("common.ui.viewPostPhotoNamed", { v1: String(item.name) }) : trUi("common.ui.viewPhotoNamed", { v1: String(item.name) })}
                onClick={(event) => {
                  event.stopPropagation()
                  if (onImageClick) onImageClick(index)
                  else setPreviewIndex(items.slice(0, index).filter(previewable).length)
                }}
              >
                <Image
                  draggable={carousel ? false : undefined}
                  className={carousel ? (multiple ? "h-full w-auto max-w-full object-cover" : "max-h-110 max-w-full rounded-xl object-contain") : undefined}
                  src={item.url}
                  alt={item.name}
                  loading="lazy"
                  decoding="async"
                  onLoad={(event) => {
                    const image = event.currentTarget
                    image.classList.toggle(
                      'media-extra-tall',
                      image.naturalWidth > 0 && image.naturalHeight / image.naturalWidth >= 1.8,
                    )
                  }}
                />
              </button>
            ) : item.kind === 'video' && item.url ? (
              <video className={carousel ? (multiple ? "h-full w-auto max-w-full object-contain" : "max-h-110 max-w-full rounded-xl object-contain") : undefined} src={item.url} controls playsInline preload={deferVideo ? 'none' : 'metadata'} aria-label={`Video: ${item.name}`} />
            ) : item.kind === 'audio' && item.url ? (
              <div className="media-file-card">
                <span>🎙️</span>
                <div><strong>{item.name}</strong><small>{formatBytes(item.sizeBytes)}</small></div>
                <audio src={item.url} controls preload="none" aria-label={trUi("common.ui.audioNamed", { v1: String(item.name) })} />
              </div>
            ) : item.url ? (
              <a className="media-file-card" href={item.url} target="_blank" rel="noopener noreferrer">
                <span aria-hidden="true">📎</span>
                <div><strong>{item.name}</strong><small>{formatBytes(item.sizeBytes)}</small></div>
              </a>
            ) : (
              <div className="media-file-card">
                <span aria-hidden="true">📎</span>
                <div><strong>{item.name}</strong><small>{formatBytes(item.sizeBytes)}</small></div>
              </div>
            )}
            {pending && onRemove && (
              <button type="button" className="media-remove" onClick={() => onRemove(index)} aria-label={trUi("common.ui.removeNamed", { v1: String(item.name) })}>×</button>
            )}
          </div>
        ))}
      </div>
      {previewIndex !== null && previews[previewIndex] && (
        <MediaViewer
          variant={viewerVariant}
          items={previews}
          activeIndex={previewIndex}
          onChange={setPreviewIndex}
          onClose={closePreview}
        />
      )}
    </>
  )
}
export default memo(MediaAttachmentsView)