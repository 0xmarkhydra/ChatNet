export type PassportCropPreset = 'original' | 'square' | 'landscape' | 'portrait'

export const PASSPORT_CROP_RATIOS: Record<Exclude<PassportCropPreset, 'original'>, number> = {
  square: 1,
  landscape: 4 / 3,
  portrait: 4 / 5,
}

export type CropRect = {
  sx: number
  sy: number
  sw: number
  sh: number
  dw: number
  dh: number
}

const MAX_OUTPUT_EDGE = 1280

/** Pure crop rectangle calculator for object-cover style framing with zoom (1..2.5) and pan (-1..1). */
export function computeCropRect(
  srcW: number,
  srcH: number,
  preset: PassportCropPreset,
  zoom = 1,
  panX = 0,
  panY = 0,
): CropRect {
  const safeW = Math.max(1, Math.round(srcW))
  const safeH = Math.max(1, Math.round(srcH))
  const safeZoom = Math.min(2.5, Math.max(1, zoom))
  const targetRatio = preset === 'original' ? safeW / safeH : PASSPORT_CROP_RATIOS[preset]

  let baseW = safeW
  let baseH = safeH
  if (safeW / safeH > targetRatio) {
    baseW = safeH * targetRatio
  } else {
    baseH = safeW / targetRatio
  }

  const sw = Math.max(1, Math.min(safeW, baseW / safeZoom))
  const sh = Math.max(1, Math.min(safeH, baseH / safeZoom))
  const maxShiftX = Math.max(0, (safeW - sw) / 2)
  const maxShiftY = Math.max(0, (safeH - sh) / 2)
  const cx = safeW / 2 + Math.min(1, Math.max(-1, panX)) * maxShiftX
  const cy = safeH / 2 + Math.min(1, Math.max(-1, panY)) * maxShiftY
  const sx = Math.max(0, Math.min(safeW - sw, cx - sw / 2))
  const sy = Math.max(0, Math.min(safeH - sh, cy - sh / 2))

  const scale = Math.min(1, MAX_OUTPUT_EDGE / Math.max(sw, sh))
  return {
    sx: Math.round(sx),
    sy: Math.round(sy),
    sw: Math.round(sw),
    sh: Math.round(sh),
    dw: Math.max(1, Math.round(sw * scale)),
    dh: Math.max(1, Math.round(sh * scale)),
  }
}

/** Crops an image file on an offscreen canvas when the user changed preset or zoom. */
export async function cropPassportImageFile(
  file: File,
  preset: PassportCropPreset,
  zoom: number,
  panX: number,
  panY: number,
): Promise<File> {
  if (preset === 'original' && zoom <= 1.01) return file
  const url = URL.createObjectURL(file)
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image()
      el.onload = () => resolve(el)
      el.onerror = () => reject(new Error('Cannot load image'))
      el.src = url
    })
    const rect = computeCropRect(img.naturalWidth || img.width, img.naturalHeight || img.height, preset, zoom, panX, panY)
    const canvas = document.createElement('canvas')
    canvas.width = rect.dw
    canvas.height = rect.dh
    const ctx = canvas.getContext('2d')
    if (!ctx) return file
    ctx.drawImage(img, rect.sx, rect.sy, rect.sw, rect.sh, 0, 0, rect.dw, rect.dh)
    const mime = file.type === 'image/png' || file.type === 'image/webp' ? file.type : 'image/jpeg'
    const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, mime, 0.88))
    if (!blob) return file
    const ext = mime === 'image/png' ? 'png' : mime === 'image/webp' ? 'webp' : 'jpg'
    const baseName = file.name.replace(/\.[^.]+$/, '') || 'passport-photo'
    return new File([blob], `${baseName}-cropped.${ext}`, { type: mime })
  } finally {
    URL.revokeObjectURL(url)
  }
}
