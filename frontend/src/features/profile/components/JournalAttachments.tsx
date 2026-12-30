import { lazy, Suspense, useState } from 'react'
import { Images, MapPin, X } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import TravelMediaViewer from './TravelMediaViewer'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { MediaAttachment } from '@/shared/utils/media'
import { formatMapCheckIn, parseMapCheckIn } from '@/shared/lib/mapCheckIn'
import { FilePreview } from './TravelMemoryDialog'

const MapPicker = lazy(() => import('@/shared/ui/PostMapPicker'))

export function JournalLocation({
  value,
  disabled,
  onChange,
}: {
  value: string
  disabled?: boolean
  onChange?: (place: string) => void
}) {
  const t = useUiTranslation()
  const [open, setOpen] = useState(false)
  const pin = parseMapCheckIn(value)
  const name = pin?.name || value
  if (!onChange)
    return (
      <div className="flex min-w-0 items-center gap-2 text-ui-label font-medium wrap-anywhere text-primary">
        <MapPin size={18} className="shrink-0" />
        {pin ? (
          <a
            target="_blank"
            rel="noopener noreferrer"
            href={
              'https://www.google.com/maps/search/?api=1&query=' +
              encodeURIComponent(pin.latitude + ',' + pin.longitude)
            }
          >
            {name}
          </a>
        ) : (
          name
        )}
      </div>
    )
  return (
    <div className="grid min-w-0 gap-1 text-ui-label font-medium">
      <span>{t('common.location')}</span>
      <div className="flex min-w-0 items-center gap-2">
        <Dialog open={open} onOpenChange={setOpen}>
          <DialogTrigger asChild>
            <Button
              disabled={disabled}
              type="button"
              variant="outline"
              size="lg"
              className="min-w-0 flex-1 justify-start bg-card text-primary"
            >
              <MapPin />
              <span className="truncate">{name || t('common.ui.locationMap')}</span>
            </Button>
          </DialogTrigger>
          <DialogContent className="max-h-[92dvh] max-w-2xl overflow-y-auto" aria-describedby={undefined}>
            <DialogTitle>{t('common.ui.locationMap')}</DialogTitle>
            <Suspense fallback={<p role="status">{t('discover.loadingMap')}</p>}>
              <MapPicker
                disabled={!!disabled}
                value={value}
                onConfirm={(point) => {
                  onChange(formatMapCheckIn({ ...point, name: point.name.trim() || t('common.location') }))
                  setOpen(false)
                }}
              />
            </Suspense>
          </DialogContent>
        </Dialog>
        {value && (
          <Button
            type="button"
            size="icon"
            variant="outline"
            disabled={disabled}
            aria-label={t('common.clear') + ' ' + name}
            onClick={() => onChange('')}
          >
            <X />
          </Button>
        )}
      </div>
      {pin && (
        <small className="text-muted-foreground">
          {pin.latitude.toFixed(6)}, {pin.longitude.toFixed(6)}
        </small>
      )}
    </div>
  )
}

export function JournalFiles({
  photos,
  files,
  busy,
  onFiles,
  onRemove,
  onReady,
}: {
  photos: MediaAttachment[]
  files: File[]
  busy: boolean
  onFiles: (files: File[]) => void
  onRemove: (ref: string) => void
  onReady: (file: File) => void
}) {
  const t = useUiTranslation()
  const [error, setError] = useState(false)
  const count = files.length + photos.length
  return (
    <div className="grid min-w-0 gap-2">
      <label className="relative flex min-h-16 cursor-pointer items-center justify-center gap-2 rounded-ui-lg border border-dashed border-primary/40 bg-card/80 p-3 text-ui-label font-medium text-primary focus-within:ring-2">
        <Images size={20} />
        {t('profile.travelFilterPhotos')} ({count}/4)
        <input
          type="file"
          multiple
          accept="image/*"
          disabled={busy || count >= 4}
          className="absolute inset-0 size-full cursor-pointer opacity-0"
          onChange={(e) => {
            const next = Array.from(e.target.files ?? [])
            e.target.value = ''
            if (
              count + next.length > 4 ||
              next.some((f) => !f.size || !f.type.startsWith('image/') || f.type === 'image/svg+xml')
            ) {
              setError(true)
              return
            }
            setError(false)
            onFiles([...files, ...next])
          }}
        />
      </label>
      {error && (
        <span role="alert" className="text-ui-label text-destructive">
          {t('profile.journalInvalidPhotos')}
        </span>
      )}
      {count > 0 && (
        <div className="grid min-w-0 grid-cols-2 gap-3 @preview-grid:grid-cols-4">
          {photos.map((photo) => (
            <div key={photo.storageRef} className="relative min-w-0">
              {photo.url && (
                <img
                  src={photo.url}
                  alt={photo.name}
                  className="aspect-video w-full rounded-ui-md object-cover"
                />
              )}
              <span className="block truncate text-ui-caption">{photo.name}</span>
              <Button
                type="button"
                disabled={busy}
                variant="secondary"
                size="icon"
                className="absolute end-1 top-1 rounded-full"
                aria-label={t('common.clear') + ' ' + photo.name}
                onClick={() => onRemove(photo.storageRef)}
              >
                <X />
              </Button>
            </div>
          ))}
          {files.map((file, i) => (
            <FilePreview
              key={i + '-' + file.name}
              file={file}
              busy={busy}
              ready={() => onReady(file)}
              invalid={() => {
                setError(true)
                onFiles(files.filter((f) => f !== file))
              }}
              remove={() => onFiles(files.filter((f) => f !== file))}
            />
          ))}
        </div>
      )}
    </div>
  )
}

export function JournalGallery({ photos, place, day }: { photos: MediaAttachment[]; place?: string; day?: string }) {
  const t = useUiTranslation()
  const [index, setIndex] = useState<number | null>(null)
  const location = place ? parseMapCheckIn(place)?.name || place : undefined
  const items = photos.flatMap((photo) => (photo.url ? [{ ...photo, url: photo.url, location, date: day }] : []))
  return (
    <div className="relative my-6">
      <div className="relative">
        {items.slice(0, 2).map((item, i) => (
          <button
            key={item.storageRef}
            type="button"
            aria-label={t('common.ui.viewMedia') + ' ' + item.name}
            className={
              i === 0
                ? 'block w-full -rotate-1 cursor-zoom-in border-7 border-solid border-white bg-white p-0 shadow-md'
                : 'absolute end-2 -bottom-2 w-[26%] max-w-48 rotate-6 cursor-zoom-in border-6 border-solid border-white bg-white p-0 shadow-lg'
            }
            onClick={() => setIndex(i)}
          >
            <img
              src={item.url}
              alt={item.name}
              className={
                i === 0
                  ? 'block aspect-[2.15] w-full object-cover'
                  : 'block aspect-[1.25] w-full object-cover'
              }
            />
          </button>
        ))}
        <span className="pointer-events-none absolute -top-2 left-1/2 h-6 w-1/5 -translate-x-1/2 -rotate-5 bg-amber-200/60" />
      </div>
      {items.length > 2 && (
        <div className="mt-5 flex gap-3">
          {items.slice(2).map((item, i) => (
            <button
              type="button"
              key={item.storageRef}
              className="cursor-zoom-in border-4 border-solid border-white p-0 shadow-md"
              onClick={() => setIndex(i + 2)}
            >
              <img alt={item.name} src={item.url} className="block h-20 w-28 object-cover" />
            </button>
          ))}
        </div>
      )}
      {index !== null && items[index] && (
        <TravelMediaViewer items={items} activeIndex={index} onChange={setIndex} onClose={() => setIndex(null)} />
      )}
    </div>
  )
}
