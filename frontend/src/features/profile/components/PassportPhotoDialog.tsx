import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react'
import { Crop, ImagePlus, Trash2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import type { MediaAttachment } from '@/shared/utils/media'
import type { ProfileRequest } from '../api/profile'
import { deletePassportPhoto, savePassportPhoto } from '../api/travelPassport'
import { uploadStagePhotos } from '../api/travelResources'
import {
  cropPassportImageFile,
  type PassportCropPreset,
} from '../utils/cropPassportImage'
import {
  MAX_PASSPORT_PHOTO_CAPTION,
  type PassportPhoto,
  type PassportPhotoSlot,
} from '../utils/passportAppearance'

const CROP_PRESETS: { id: PassportCropPreset; key: 'profile.passportCropOriginal' | 'profile.passportCropSquare' | 'profile.passportCropLandscape' | 'profile.passportCropPortrait'; frameClass: string }[] = [
  { id: 'original', key: 'profile.passportCropOriginal', frameClass: 'aspect-[4/3]' },
  { id: 'square', key: 'profile.passportCropSquare', frameClass: 'aspect-square' },
  { id: 'landscape', key: 'profile.passportCropLandscape', frameClass: 'aspect-[4/3]' },
  { id: 'portrait', key: 'profile.passportCropPortrait', frameClass: 'aspect-[4/5]' },
]

export default function PassportPhotoDialog({
  slot,
  existing,
  request,
  upload,
  onSaved,
  onRemoved,
  onClose,
}: {
  slot: PassportPhotoSlot | null
  existing?: PassportPhoto
  request?: ProfileRequest
  upload?: (files: File[]) => Promise<MediaAttachment[]>
  onSaved: (photo: PassportPhoto) => void
  onRemoved: (slot: PassportPhotoSlot) => void
  onClose: () => void
}) {
  const t = useUiTranslation()
  const [selectedFile, setSelectedFile] = useState<File | null>(null)
  const [previewUrl, setPreviewUrl] = useState<string | null>(null)
  const [preset, setPreset] = useState<PassportCropPreset>('square')
  const [zoom, setZoom] = useState(1)
  const [pan, setPan] = useState({ x: 0, y: 0 })
  const [showCaption, setShowCaption] = useState(Boolean(existing?.caption))
  const [caption, setCaption] = useState(existing?.caption ?? '')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const dragStart = useRef<{ x: number; y: number; px: number; py: number } | null>(null)
  const fileInputRef = useRef<HTMLInputElement | null>(null)
  const previewUrlRef = useRef<string | null>(null)

  useEffect(() => () => {
    if (previewUrlRef.current) {
      URL.revokeObjectURL(previewUrlRef.current)
      previewUrlRef.current = null
    }
  }, [])

  const activeUrl = previewUrl ?? existing?.url ?? null
  const activePresetClass = CROP_PRESETS.find(item => item.id === preset)?.frameClass ?? 'aspect-square'
  const canCrop = Boolean(selectedFile)

  const handleFilePicked = (file: File | undefined) => {
    if (!file) return
    if (previewUrlRef.current) URL.revokeObjectURL(previewUrlRef.current)
    const nextUrl = URL.createObjectURL(file)
    previewUrlRef.current = nextUrl
    setPreviewUrl(nextUrl)
    setSelectedFile(file)
    setPreset('square')
    setZoom(1)
    setPan({ x: 0, y: 0 })
    setError(null)
  }

  const handlePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (!canCrop) return
    event.currentTarget.setPointerCapture(event.pointerId)
    dragStart.current = { x: event.clientX, y: event.clientY, px: pan.x, py: pan.y }
  }

  const handlePointerMove = (event: ReactPointerEvent<HTMLDivElement>) => {
    if (!dragStart.current || !canCrop) return
    const dx = (dragStart.current.x - event.clientX) / 110
    const dy = (dragStart.current.y - event.clientY) / 110
    setPan({
      x: Math.min(1, Math.max(-1, dragStart.current.px + dx)),
      y: Math.min(1, Math.max(-1, dragStart.current.py + dy)),
    })
  }

  const handlePointerUp = () => {
    dragStart.current = null
  }

  const handleSave = async () => {
    if (!slot || !request || !selectedFile) return
    setBusy(true)
    setError(null)
    try {
      const processed = await cropPassportImageFile(selectedFile, preset, zoom, pan.x, pan.y)
      const uploader = upload ?? (files => uploadStagePhotos(request, files))
      const uploaded = await uploader([processed])
      const image = uploaded.find(item => item.kind === 'image')
      if (!image) throw new Error('Invalid photo upload')
      const finalCaption = showCaption ? caption.trim().slice(0, MAX_PASSPORT_PHOTO_CAPTION) : ''
      const saved = await savePassportPhoto(request, slot, image, finalCaption, AbortSignal.timeout(30000))
      onSaved(saved)
      onClose()
    } catch {
      setError(t('profile.passportPhotoSaveError'))
    } finally {
      setBusy(false)
    }
  }

  const handleRemove = async () => {
    if (!slot || !request) return
    setBusy(true)
    setError(null)
    try {
      await deletePassportPhoto(request, slot, AbortSignal.timeout(15000))
      onRemoved(slot)
      onClose()
    } catch {
      setError(t('profile.passportPhotoSaveError'))
    } finally {
      setBusy(false)
    }
  }

  return (
    <Dialog open={slot !== null} onOpenChange={open => { if (!open && !busy) onClose() }}>
      {slot !== null && (
        <DialogContent className="grid max-h-[92dvh] max-w-sm gap-3 overflow-y-auto p-5">
          <DialogTitle className="pe-7">{t('profile.passportPhotoSlot', { slot })}</DialogTitle>

          {/* Instant Polaroid preview */}
          <div className="grid place-items-center rounded-ui-lg bg-muted/50 p-3">
            {activeUrl ? (
              <div className={cn(
                'w-full max-w-[230px] rounded-ui-sm border border-solid border-slate-200 bg-white shadow-sm transition-all',
                showCaption ? 'p-1.5 pb-1' : 'p-1',
              )}>
                <div
                  onPointerDown={handlePointerDown}
                  onPointerMove={handlePointerMove}
                  onPointerUp={handlePointerUp}
                  onPointerCancel={handlePointerUp}
                  className={cn(
                    'relative w-full overflow-hidden rounded-[2px] bg-slate-200 select-none',
                    activePresetClass,
                    canCrop && 'cursor-grab active:cursor-grabbing touch-none',
                  )}
                >
                  <img
                    src={activeUrl}
                    alt={caption || t('profile.passportPhotoSlot', { slot })}
                    draggable={false}
                    className={cn('size-full', preset === 'original' && !canCrop ? 'object-contain bg-slate-100' : 'object-cover')}
                    style={canCrop ? {
                      objectPosition: `${50 + pan.x * 50}% ${50 + pan.y * 50}%`,
                      transform: `scale(${zoom})`,
                    } : undefined}
                  />
                </div>
                {showCaption && (
                  <p className="m-0 min-h-6 truncate pt-1.5 text-center text-ui-caption font-medium text-slate-700">
                    {caption.trim() || t('profile.passportPhotoCaptionPlaceholder')}
                  </p>
                )}
              </div>
            ) : (
              <button
                type="button"
                disabled={busy}
                onClick={() => fileInputRef.current?.click()}
                className="grid aspect-square w-full max-w-[210px] cursor-pointer place-content-center justify-items-center gap-1.5 rounded-ui-lg border-2 border-dashed border-border bg-card text-muted-foreground hover:border-primary hover:text-primary"
              >
                <ImagePlus size={28} aria-hidden="true" />
                <span className="text-ui-label font-medium">{t('profile.passportPhotoAdd')}</span>
              </button>
            )}
          </div>

          {/* Optional crop controls (shown after picking a photo file) */}
          {canCrop && (
            <div className="grid gap-2 rounded-ui-md border border-border bg-card p-3">
              <div className="flex items-center gap-1.5 text-ui-caption font-semibold text-foreground">
                <Crop size={14} aria-hidden="true" />
                <span>{t('profile.passportCropLabel')}</span>
              </div>
              <div className="grid grid-cols-4 gap-1.5">
                {CROP_PRESETS.map(item => (
                  <button
                    key={item.id}
                    type="button"
                    aria-pressed={preset === item.id}
                    onClick={() => { setPreset(item.id); setPan({ x: 0, y: 0 }) }}
                    className="min-h-control-touch cursor-pointer rounded-ui-sm border border-border bg-background px-1.5 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
                  >
                    {t(item.key)}
                  </button>
                ))}
              </div>
              <label className="grid gap-1 text-ui-caption text-muted-foreground">
                <span className="flex justify-between">
                  <span>{t('profile.passportCropZoom')}</span>
                  <span className="tabular-nums">{zoom.toFixed(1)}×</span>
                </span>
                <input
                  type="range"
                  min={1}
                  max={2.5}
                  step={0.1}
                  value={zoom}
                  onChange={event => setZoom(Number(event.target.value))}
                  className="w-full accent-primary"
                />
              </label>
            </div>
          )}

          {/* Optional white Polaroid caption strip toggle */}
          <div className="grid gap-2 rounded-ui-md border border-border bg-card p-3">
            <label className="flex cursor-pointer items-center justify-between gap-3 text-ui-label font-medium text-foreground">
              <span>{t('profile.passportPhotoWriteCaption')}</span>
              <input
                type="checkbox"
                checked={showCaption}
                disabled={busy}
                onChange={event => setShowCaption(event.target.checked)}
                className="size-4 accent-primary"
              />
            </label>
            {showCaption && (
              <input
                type="text"
                value={caption}
                maxLength={MAX_PASSPORT_PHOTO_CAPTION}
                disabled={busy}
                placeholder={t('profile.passportPhotoCaptionPlaceholder')}
                onChange={event => setCaption(event.target.value.slice(0, MAX_PASSPORT_PHOTO_CAPTION))}
                className="min-h-control-touch w-full rounded-ui-md border border-border bg-background px-3 text-ui-body font-normal text-foreground"
              />
            )}
          </div>

          {error && <p role="alert" className="m-0 text-ui-caption text-destructive">{error}</p>}

          <input
            ref={fileInputRef}
            type="file"
            accept="image/*"
            className="sr-only"
            disabled={busy}
            onChange={event => {
              const file = event.target.files?.[0]
              event.target.value = ''
              handleFilePicked(file)
            }}
          />

          <div className="flex flex-wrap gap-2">
            {selectedFile ? (
              <>
                <Button type="button" className="flex-1" disabled={busy} onClick={() => void handleSave()}>
                  {t('common.save')}
                </Button>
                <Button type="button" variant="outline" disabled={busy} onClick={() => fileInputRef.current?.click()}>
                  {t('profile.passportPhotoReplace')}
                </Button>
              </>
            ) : (
              <>
                <Button type="button" className="flex-1" disabled={busy} onClick={() => fileInputRef.current?.click()}>
                  <ImagePlus size={16} aria-hidden="true" />
                  {existing ? t('profile.passportPhotoReplace') : t('profile.passportPhotoAdd')}
                </Button>
                {existing && (
                  <Button type="button" variant="outline" disabled={busy} onClick={() => void handleRemove()}>
                    <Trash2 size={16} aria-hidden="true" />
                    {t('profile.passportPhotoRemove')}
                  </Button>
                )}
              </>
            )}
          </div>
        </DialogContent>
      )}
    </Dialog>
  )
}
