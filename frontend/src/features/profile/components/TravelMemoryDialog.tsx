import { lazy, Suspense, useCallback, useId, useState } from 'react'
import { CloudUpload, Images, MapPin, Plus, Trash2, X, ImagePlus } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { useTravelAlbum } from '../hooks/useTravelAlbum'

const MapPicker = lazy(() => import('@/shared/ui/PostMapPicker'))

type Album = ReturnType<typeof useTravelAlbum>

export function FilePreview({
  file,
  remove,
  busy,
  ready,
  invalid,
}: {
  ready: () => void
  invalid: () => void
  file: File
  remove: () => void
  busy: boolean
}) {
  const t = useUiTranslation()
  const attach = useCallback(
    (node: HTMLVideoElement | HTMLImageElement | null) => {
      if (!node) return
      const src = URL.createObjectURL(file)
      node.src = src
      return () => URL.revokeObjectURL(src)
    },
    [file],
  )
  return (
    <div className="relative min-w-0">
      {file.type.startsWith('video/') ? (
        <video
          ref={attach}
          onLoadedMetadata={ready}
          onError={invalid}
          muted
          playsInline
          controls
          preload="metadata"
          className="aspect-video w-full rounded-ui-md bg-muted object-cover"
        />
      ) : (
        <img
          ref={attach}
          onLoad={ready}
          onError={invalid}
          alt={file.name}
          className="aspect-video w-full rounded-ui-md object-cover"
        />
      )}
      <span className="block truncate text-ui-caption text-muted-foreground">{file.name}</span>
      <Button
        type="button"
        size="icon"
        variant="secondary"
        disabled={busy}
        className="absolute end-1 top-1 rounded-full"
        aria-label={t('common.clear') + ' ' + file.name}
        onClick={remove}
      >
        <X />
      </Button>
    </div>
  )
}

export function AddTravelMemory({
  places,
  deviceOnly,
  save,
  disabled,
  outline,
}: {
  disabled: boolean
  outline?: boolean
  places: string[]
  deviceOnly: boolean
  save: (files: File[], place: string, deviceOnly: boolean) => Promise<void>
}) {
  const t = useUiTranslation()
  const options = useId()
  const [local, setLocal] = useState(false)
  const [open, setOpen] = useState(false)
  const [files, setFiles] = useState<File[]>([])
  const [loaded, setLoaded] = useState<Set<File>>(() => new Set())
  const readyToSave = files.length > 0 && files.length <= 12 && files.every((file) => loaded.has(file))
  const [mapOpen, setMapOpen] = useState(false)
  const [place, setPlace] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  function reset() {
    setFiles([])
    setLoaded(new Set())
    setMapOpen(false)
    setPlace('')
    setError(false)
    setOpen(false)
  }
  async function submit() {
    if (mapOpen || busy || !readyToSave || !place.trim()) return
    setBusy(true)
    setError(false)
    try {
      await save(files, place, local)
      reset()
    } catch {
      setError(true)
    } finally {
      setBusy(false)
    }
  }
  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        if (!busy) {
          if (next) {
            setLocal(deviceOnly)
            setOpen(true)
          } else reset()
        }
      }}
    >
      <DialogTrigger asChild>
        <Button size="lg" variant={outline ? 'outline' : 'default'} disabled={disabled}>
          {outline ? <ImagePlus /> : <Plus />}
          {t('profile.previewAddMemory')}
        </Button>
      </DialogTrigger>
      <DialogContent showCloseButton={!busy} className="max-h-[90dvh] max-w-xl overflow-y-auto">
        <DialogTitle>{t('profile.previewAddMemory')}</DialogTitle>
        <DialogDescription>{t(local ? 'profile.albumDevice' : 'profile.albumAccount')}</DialogDescription>
        <form
          className="grid min-w-0 gap-4"
          onSubmit={(e) => {
            e.preventDefault()
            void submit()
          }}
        >
          <label className="relative grid min-h-28 cursor-pointer place-items-center content-center gap-2 rounded-ui-xl border-2 border-dashed border-primary/30 bg-accent/60 p-4 text-ui-body font-semibold text-primary focus-within:ring-2">
            <Images size={28} />
            {t('profile.albumChoose')}
            <input
              className="absolute inset-0 size-full cursor-pointer opacity-0"
              type="file"
              accept="image/*,video/*"
              multiple
              disabled={busy}
              onChange={(e) => {
                const added = Array.from(e.target.files ?? [])
                e.target.value = ''
                if (
                  added.some((f) => !f.size || !/^(image|video)\//.test(f.type) || f.type === 'image/svg+xml')
                ) {
                  setError(true)
                  return
                }
                setError(false)
                setFiles((prev) =>
                  Array.from(
                    new Map(
                      [...prev, ...added].map((f) => [JSON.stringify([f.name, f.size, f.lastModified]), f]),
                    ).values(),
                  ),
                )
              }}
            />
          </label>
          {files.length > 12 && (
            <p role="alert" className="m-0 text-ui-label text-destructive">
              {t('profile.albumLimit')}
            </p>
          )}
          {files.length > 0 && (
            <div className="grid max-h-64 min-w-0 grid-cols-2 gap-3 overflow-y-auto">
              {files.map((file) => (
                <FilePreview
                  key={JSON.stringify([file.name, file.size, file.lastModified])}
                  file={file}
                  ready={() => setLoaded((prev) => new Set(prev).add(file))}
                  invalid={() => {
                    setError(true)
                    setFiles((prev) => prev.filter((f) => f !== file))
                  }}
                  busy={busy}
                  remove={() => {
                    setFiles(files.filter((f) => f !== file))
                    setLoaded((prev) => {
                      const next = new Set(prev)
                      next.delete(file)
                      return next
                    })
                  }}
                />
              ))}
            </div>
          )}
          <label className="grid min-w-0 gap-2 text-ui-label font-medium">
            <span className="flex items-center gap-2">
              <MapPin size={17} />
              {t('common.location')}
            </span>
            <Input
              required
              maxLength={120}
              disabled={busy}
              list={options}
              placeholder={t('profile.travelSelectPlace')}
              value={place}
              onChange={(e) => setPlace(e.target.value)}
            />
          </label>
          <Button
            type="button"
            variant="outline"
            disabled={busy}
            aria-expanded={mapOpen}
            onClick={() => setMapOpen(!mapOpen)}
          >
            <MapPin />
            {t('common.ui.locationMap')}
          </Button>
          {mapOpen && (
            <Suspense fallback={<small>{t('discover.loadingMap')}</small>}>
              <MapPicker
                value=""
                disabled={busy}
                onConfirm={(pin) => {
                  setPlace(pin.name.trim() || [pin.latitude.toFixed(6), pin.longitude.toFixed(6)].join(', '))
                  setMapOpen(false)
                }}
              />
            </Suspense>
          )}
          <datalist id={options}>
            {places.map((label) => (
              <option value={label} key={label} />
            ))}
          </datalist>
          {error && (
            <p role="alert" className="m-0 text-ui-label text-destructive">
              {t('profile.travelSaveError')}
            </p>
          )}
          <div className="flex flex-wrap justify-end gap-2">
            <Button type="button" variant="outline" disabled={busy} onClick={reset}>
              {t('common.cancel')}
            </Button>
            <Button type="submit" disabled={mapOpen || busy || !readyToSave || !place.trim()}>
              {t(busy ? 'common.loading' : local ? 'profile.albumSaveDevice' : 'profile.albumSave')}
            </Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  )
}

export function TravelMemoryAction({
  sync = false,
  id,
  name,
  remove,
}: {
  id: string
  name: string
  sync?: boolean
  remove: Album['remove']
}) {
  const t = useUiTranslation()
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  return (
    <Dialog>
      <DialogTrigger asChild>
        <Button
          type="button"
          variant="secondary"
          size="icon"
          className={sync ? 'absolute start-2 top-2 rounded-full' : 'absolute end-2 top-2 rounded-full'}
          aria-label={t(sync ? 'profile.albumSync' : 'common.clear') + ' ' + name}
        >
          {sync ? <CloudUpload /> : <Trash2 />}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogTitle>{t(sync ? 'profile.albumSync' : 'common.deleteConfirm')}</DialogTitle>
        <DialogDescription className="wrap-anywhere">
          {name}
          {sync && <span className="mt-2 block">{t('profile.albumMove')}</span>}
        </DialogDescription>
        {error && <p role="alert">{t('profile.travelSaveError')}</p>}
        <Button
          variant={sync ? 'default' : 'destructive'}
          disabled={busy}
          onClick={() => {
            setBusy(true)
            void remove(id).catch(() => {
              setBusy(false)
              setError(true)
            })
          }}
        >
          {t(sync ? 'profile.albumSync' : 'common.clear')}
        </Button>
      </DialogContent>
    </Dialog>
  )
}
