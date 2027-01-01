import { useUiTranslation } from '@/shared/i18n/locale'
import { memo, useState } from 'react'
import { useMomentumScroll } from '../hooks/useMomentumScroll'
import StableAttachmentImage from './StableAttachmentImage'
import type { MediaAttachment } from '../utils/media'
import { formatBytes } from '../utils/format'
import MediaViewer from './MediaViewer'
import MediaVideo from './MediaVideo'

const previewable = (item: MediaAttachment): item is MediaAttachment & { url: string } =>
  Boolean(item.url) && (item.kind === 'image' || item.kind === 'video')

function MediaAttachmentsView({
  items,
  pending = false,
  deferVideo = false,
  layout = 'grid',
  onRemove,
  onImageClick,
  retainImageSource = false,
  maxVisible,
}: {
  items?: MediaAttachment[]
  pending?: boolean
  deferVideo?: boolean
  layout?: 'grid' | 'carousel'
  retainImageSource?: boolean
  /** Tiles shown before the last one covers the rest with "+N". Applies to photo and video grids only. */
  maxVisible?: number
  onRemove?: (index: number) => void
  onImageClick?: (index: number) => void
}) {
  const trUi = useUiTranslation()

  const [previewIndex, setPreviewIndex] = useState<number | null>(null)
  const carousel = layout === 'carousel'
  const multiple = (items?.length ?? 0) > 1
  const { dragging, handlers } = useMomentumScroll(carousel && multiple)
  if (!items?.length) return null
  const previews = items.filter(previewable)
  const visible = maxVisible && !carousel && previews.length === items.length ? items.slice(0, maxVisible) : items
  const hiddenCount = items.length - visible.length

  const Image = retainImageSource ? StableAttachmentImage : 'img'
  return (
    <>
      <div data-slot={carousel ? 'post-media-carousel' : undefined}
        {...handlers}
        className={carousel ? (multiple ? `media-carousel relative flex w-full min-w-0 max-w-full gap-2 overflow-x-auto overscroll-x-contain snap-none select-none [scrollbar-width:none] [&::-webkit-scrollbar]:hidden ${dragging ? 'media-carousel-dragging cursor-grabbing' : 'cursor-grab [&_button]:cursor-grab'}` : 'media-carousel flex w-full min-w-0 max-w-full') : `media-attachments ${pending ? 'pending-media' : ''} ${items.length > 1 ? 'media-grid' : ''} media-count-${Math.min(items.length, 4)}`}>
        {visible.map((item, index) => (
          <div className={carousel ? (multiple ? "relative flex h-56 max-w-[85%] shrink-0 overflow-hidden rounded-xl bg-muted app-desktop:h-72" : "relative min-w-0 max-w-full overflow-hidden rounded-xl") : `media-item media-${item.kind}`} data-attachment-index={index} key={`${item.storageRef}:${index}`}>
            {item.kind === 'image' && item.url ? (
              <button
                type="button"
                className={carousel ? 'block h-full max-w-full border-0 bg-transparent p-0' : onImageClick ? 'media-image-button open-post' : 'media-image-button'}
                aria-label={trUi(onImageClick ? 'common.ui.viewPostPhotoNamed' : 'common.ui.viewPhotoNamed', { v1: item.name })}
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
              <MediaVideo className={carousel ? (multiple ? "h-full w-auto max-w-full object-contain" : "h-auto w-auto max-h-110 max-w-full rounded-xl object-contain") : undefined} src={item.url} name={item.name} deferVideo={deferVideo && !carousel} onOpen={onImageClick ? () => onImageClick(index) : undefined} />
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
            {hiddenCount > 0 && index === visible.length - 1 && (
              <span data-slot="media-more" className="pointer-events-none absolute inset-0 grid place-items-center bg-black/50 text-ui-display font-bold text-white">+{hiddenCount + 1}</span>
            )}
            {onRemove && (
              <button type="button" className={carousel ? "media-carousel-remove right-2 top-2 z-10 grid size-8 place-items-center rounded-full border-0 bg-black/70 p-0 text-white hover:bg-black" : "media-remove"} onClick={() => onRemove(index)} aria-label={trUi("common.ui.removeNamed", { v1: String(item.name) })}>×</button>
            )}
          </div>
        ))}
      </div>
      {previewIndex !== null && previews[previewIndex] && (
        <MediaViewer
          items={previews}
          activeIndex={previewIndex}
          onChange={setPreviewIndex}
          onClose={() => setPreviewIndex(null)}
        />
      )}
    </>
  )
}
export default memo(MediaAttachmentsView)
