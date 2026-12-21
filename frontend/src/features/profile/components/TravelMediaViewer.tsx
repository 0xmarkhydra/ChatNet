import { useState } from 'react'
import { MapPinned, Maximize2 } from 'lucide-react'
import MediaViewer from '@/shared/ui/MediaViewer'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { MediaAttachment } from '@/shared/utils/media'
import { cn } from '@/shared/lib/utils'

export type TravelMedia = MediaAttachment & { url: string; location?: string; date?: string }
const mediaKey = (item: TravelMedia) => JSON.stringify([item.id, item.storageRef, item.url, item.location, item.date])

export default function TravelMediaViewer({ items, activeIndex, onChange, onClose, modal = false }: {
  items: TravelMedia[]
  activeIndex: number
  onChange: (index: number) => void
  onClose: () => void
  modal?: boolean
}) {
  const locale = useUiLocale()
  return <MediaViewer variant="fullscreen" modal={modal} items={items} activeIndex={activeIndex}
    renderCaption={index => {
      const item = items[index]
      if (!item || (!item.location && !item.date)) return null
      return <div className="flex min-w-0 items-start gap-2">
        {item.location && <MapPinned size={22} className="mt-0.5 shrink-0" aria-hidden="true" />}
        <div className="min-w-0">
          {item.location && <strong className="block wrap-anywhere text-ui-section font-bold">{item.location}</strong>}
          {item.date && <time className="block text-ui-caption text-white/80" dateTime={item.date}>{formatUiDate(item.date, locale, { dateStyle: 'long', ...(item.date.length === 10 ? { timeZone: 'UTC' } : {}) })}</time>}
        </div>
      </div>
    }} onChange={onChange} onClose={onClose} />
}

/** Open real cover images without taking over the surrounding card's navigation. */
export function TravelPhotoOpener({ items, initialIndex = 0, className, modal = false, icon = true, onOpen }: {
  items: TravelMedia[]
  initialIndex?: number
  className?: string
  modal?: boolean
  icon?: boolean
  onOpen?: () => void
}) {
  const t = useUiTranslation()
  const [selected, setSelected] = useState<string | null>(null)
  const activeIndex = items.findIndex(item => mediaKey(item) === selected)
  if (selected !== null && activeIndex < 0) setSelected(null)
  if (!items[initialIndex]) return null
  return <>
    <button type="button" aria-label={t('common.ui.viewMedia')} className={cn('cursor-zoom-in border-0 focus-visible:outline-2 focus-visible:outline-white', icon ? 'grid size-9 place-items-center rounded-full bg-black/50 text-white hover:bg-black/70' : 'bg-transparent p-0', className)}
      onClick={() => { setSelected(mediaKey(items[initialIndex])); onOpen?.() }}>
      {icon && <Maximize2 size={18} aria-hidden="true" />}
    </button>
    {activeIndex >= 0 && <TravelMediaViewer modal={modal} items={items} activeIndex={activeIndex} onChange={index => setSelected(items[index] ? mediaKey(items[index]) : null)} onClose={() => setSelected(null)} />}
  </>
}

/** Keep the original thumbnail layout while sharing the fullscreen viewer. */
export function TravelPhotoGrid({ photos, location, date, className, imageClassName, modal = false }: {
  photos: MediaAttachment[]
  location?: string
  date?: string
  className?: string
  imageClassName?: string
  modal?: boolean
}) {
  const t = useUiTranslation()
  const [selected, setSelected] = useState<string | null>(null)
  const items = photos.flatMap(photo => photo.kind === 'image' && photo.url ? [{ ...photo, url: photo.url, location, date }] : [])
  const activeIndex = items.findIndex(item => mediaKey(item) === selected)
  if (selected !== null && activeIndex < 0) setSelected(null)
  if (!items.length) return null
  return <>
    <div className={className}>
      {items.map(item => <button key={mediaKey(item)} type="button" aria-label={t('common.ui.viewMedia') + ' ' + item.name}
        className="block min-w-0 cursor-zoom-in border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-primary" onClick={() => setSelected(mediaKey(item))}>
        <img src={item.url} alt={item.name} loading="lazy" decoding="async" className={cn('block object-cover', imageClassName)} />
      </button>)}
    </div>
    {activeIndex >= 0 && <TravelMediaViewer modal={modal} items={items} activeIndex={activeIndex}
      onChange={index => setSelected(items[index] ? mediaKey(items[index]) : null)} onClose={() => setSelected(null)} />}
  </>
}
