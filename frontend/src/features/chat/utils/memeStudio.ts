export type MemeStamp = 'none' | 'questions' | 'shock' | 'hmm' | 'anger' | 'cool'

export type MemeStudioOptions = {
  dieCutBorder: boolean
  stamp: MemeStamp
  caption: string
}

export const MEME_STAMPS: ReadonlyArray<{ id: MemeStamp; label: string }> = [
  { id: 'questions', label: '???' },
  { id: 'shock', label: '!!??' },
  { id: 'hmm', label: 'hmm..' },
  { id: 'anger', label: '💢' },
  { id: 'cool', label: 'COOL' },
]

export const DEFAULT_MEME_OPTIONS: MemeStudioOptions = {
  dieCutBorder: true,
  stamp: 'none',
  caption: '',
}

export function normalizeMemeCaption(raw: string): string {
  return raw.replace(/\s+/g, ' ').trim().slice(0, 28)
}

export function hasMemeEdits(options: MemeStudioOptions): boolean {
  return options.dieCutBorder || options.stamp !== 'none' || normalizeMemeCaption(options.caption) !== ''
}

function loadBitmap(blob: Blob): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const url = URL.createObjectURL(blob)
    const img = new Image()
    img.onload = () => {
      URL.revokeObjectURL(url)
      resolve(img)
    }
    img.onerror = () => {
      URL.revokeObjectURL(url)
      reject(new Error('Could not decode sticker image'))
    }
    img.src = url
  })
}

function drawOutlinedText(
  ctx: CanvasRenderingContext2D,
  text: string,
  x: number,
  y: number,
  font: string,
  fill: string,
  stroke = '#FFFFFF',
  strokeWidth = 10,
  angle = 0,
) {
  ctx.save()
  ctx.translate(x, y)
  if (angle) ctx.rotate(angle)
  ctx.font = font
  ctx.textAlign = 'center'
  ctx.textBaseline = 'middle'
  ctx.lineJoin = 'round'
  ctx.miterLimit = 2
  ctx.strokeStyle = stroke
  ctx.lineWidth = strokeWidth
  ctx.strokeText(text, 0, 0)
  ctx.fillStyle = fill
  ctx.fillText(text, 0, 0)
  ctx.restore()
}

function drawStamp(ctx: CanvasRenderingContext2D, stamp: MemeStamp, size: number) {
  if (stamp === 'none') return
  const fontBase = `'Be Vietnam Pro', 'Inter', system-ui, sans-serif`
  if (stamp === 'questions') {
    drawOutlinedText(ctx, '?', size * 0.2, size * 0.2, `800 ${Math.round(size * 0.14)}px ${fontBase}`, '#126DF7', '#FFFFFF', 10, -0.22)
    drawOutlinedText(ctx, '?', size * 0.8, size * 0.18, `800 ${Math.round(size * 0.16)}px ${fontBase}`, '#EF4DBB', '#FFFFFF', 11, 0.2)
    drawOutlinedText(ctx, '?', size * 0.86, size * 0.34, `800 ${Math.round(size * 0.11)}px ${fontBase}`, '#FF9F0E', '#FFFFFF', 9, 0.35)
    return
  }
  if (stamp === 'shock') {
    drawOutlinedText(ctx, '!!??', size * 0.26, size * 0.16, `800 ${Math.round(size * 0.14)}px ${fontBase}`, '#E11D48', '#FFFFFF', 12, -0.14)
    return
  }
  if (stamp === 'hmm') {
    const cx = size * 0.76
    const cy = size * 0.18
    ctx.save()
    ctx.fillStyle = '#FFFFFF'
    ctx.strokeStyle = '#111B33'
    ctx.lineWidth = 4
    ctx.beginPath()
    ctx.ellipse(cx, cy, size * 0.18, size * 0.1, 0, 0, Math.PI * 2)
    ctx.fill()
    ctx.stroke()
    ctx.restore()
    drawOutlinedText(ctx, 'hmm..', cx, cy, `700 ${Math.round(size * 0.085)}px ${fontBase}`, '#111B33', '#FFFFFF', 0)
    return
  }
  if (stamp === 'anger') {
    drawOutlinedText(ctx, '💢', size * 0.8, size * 0.18, `800 ${Math.round(size * 0.16)}px ${fontBase}`, '#E11D48', '#FFFFFF', 10, 0.12)
    return
  }
  if (stamp === 'cool') {
    drawOutlinedText(ctx, 'COOL', size * 0.76, size * 0.18, `800 ${Math.round(size * 0.12)}px ${fontBase}`, '#0EA5E9', '#FFFFFF', 12, 0.14)
  }
}

/**
 * Composes a client-side die-cut meme sticker (white contour, optional comic
 * stamp, and optional Be Vietnam Pro caption) onto a transparent 512x512 PNG.
 */
export async function composeMemeSticker(source: Blob, options: MemeStudioOptions): Promise<File> {
  const size = 512
  const pad = 28
  const caption = normalizeMemeCaption(options.caption)
  const img = await loadBitmap(source)

  const base = document.createElement('canvas')
  base.width = size
  base.height = size
  const bctx = base.getContext('2d')
  if (!bctx) throw new Error('Canvas unavailable')
  bctx.imageSmoothingEnabled = true
  bctx.imageSmoothingQuality = 'high'

  const maxW = size - pad * 2
  const maxH = size - pad * 2 - (caption ? 64 : 0)
  const scale = Math.min(maxW / img.naturalWidth, maxH / img.naturalHeight)
  const dw = Math.round(img.naturalWidth * scale)
  const dh = Math.round(img.naturalHeight * scale)
  const dx = Math.round((size - dw) / 2)
  const dy = Math.round((size - (caption ? 64 : 0) - dh) / 2)
  bctx.drawImage(img, dx, dy, dw, dh)

  const out = document.createElement('canvas')
  out.width = size
  out.height = size
  const octx = out.getContext('2d')
  if (!octx) throw new Error('Canvas unavailable')
  octx.imageSmoothingEnabled = true
  octx.imageSmoothingQuality = 'high'

  if (options.dieCutBorder) {
    const sil = document.createElement('canvas')
    sil.width = size
    sil.height = size
    const sctx = sil.getContext('2d')
    if (sctx) {
      sctx.drawImage(base, 0, 0)
      sctx.globalCompositeOperation = 'source-in'
      sctx.fillStyle = '#FFFFFF'
      sctx.fillRect(0, 0, size, size)
      const r = 6
      for (let i = 0; i < 16; i++) {
        const ang = (Math.PI * 2 * i) / 16
        octx.drawImage(sil, Math.cos(ang) * r, Math.sin(ang) * r)
      }
    }
  }

  octx.drawImage(base, 0, 0)
  drawStamp(octx, options.stamp, size)

  if (caption) {
    const fontBase = `'Be Vietnam Pro', 'Inter', system-ui, sans-serif`
    const fontSize = caption.length > 18 ? 38 : caption.length > 12 ? 44 : 50
    drawOutlinedText(octx, caption, size / 2, size - 44, `800 ${fontSize}px ${fontBase}`, '#111B33', '#FFFFFF', 12)
  }

  const blob = await new Promise<Blob>((resolve, reject) => {
    out.toBlob(result => (result ? resolve(result) : reject(new Error('PNG export failed'))), 'image/png')
  })
  return new File([blob], 'sticker-meme.png', { type: 'image/png' })
}
