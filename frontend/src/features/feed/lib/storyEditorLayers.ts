export const storyFonts = [
  { id: 'classic', label: 'Classic', family: 'system-ui, sans-serif', weight: 700 },
  { id: 'deco', label: 'Deco', family: 'system-ui, sans-serif', weight: 400 },
  { id: 'bubble', label: 'Bubble', family: '"Arial Rounded MT Bold", system-ui, sans-serif', weight: 800 },
  { id: 'elegant', label: 'Elegant', family: 'Georgia, serif', weight: 400 },
  { id: 'typewriter', label: 'Typewriter', family: '"Courier New", monospace', weight: 700 },
] as const
export type StoryTextFormat = { font: typeof storyFonts[number]['id']; size: number; align: 'left' | 'center' | 'right'; background: 'none' | 'dark' | 'light' }
export const defaultStoryTextFormat: StoryTextFormat = { font: 'classic', size: 44, align: 'center', background: 'none' }
export function storyFont(format: StoryTextFormat) { return storyFonts.find(font => font.id === format.font) ?? storyFonts[0] }
export function storyTextBackground(format: StoryTextFormat) { return format.background === 'dark' ? '#000c' : format.background === 'light' ? '#fffd' : 'transparent' }
export type LayerTransform = { x: number; y: number; scale: number; rotation: number }
export type StoryLayer = LayerTransform & (
  | { id: string; kind: 'text'; text: string; color: string; format?: StoryTextFormat }
  | { id: string; kind: 'image'; file: File }
)
export type StoryFilter = 'none' | 'warm' | 'mono' | 'vivid'
export type StoryStroke = { color: string; points: { x: number; y: number }[] }
export type StoryComposition = { layers: StoryLayer[]; filter: StoryFilter; strokes: StoryStroke[] }
export const emptyComposition: StoryComposition = { layers: [], filter: 'none', strokes: [] }
export const storyFilters: Record<StoryFilter, string> = {
  none: 'none', warm: 'sepia(0.3) saturate(1.25)', mono: 'grayscale(1)', vivid: 'saturate(1.6) contrast(1.1)',
}
export const storyColors = ['#ffffff', '#000000', '#ffcc00', '#ff5978', '#55e0c0', '#88baff'] as const
export const clamp = (value: number, min: number, max: number) => Math.max(min, Math.min(max, value))
export const newTransform = (): LayerTransform => ({ x: 360, y: 640, scale: 1, rotation: 0 })
export function wrapStoryText(ctx: CanvasRenderingContext2D, text: string): string[] {
  const lines: string[] = []
  for (const paragraph of text.split('\n')) {
    let line = ''
    for (const char of paragraph) {
      if (ctx.measureText(line + char).width > 600 && line) { lines.push(line); line = '' }
      line += char
    }
    lines.push(line)
  }
  return lines
}
export async function decodeStoryImage(file: File): Promise<HTMLImageElement> {
  const url = URL.createObjectURL(file)
  try {
    const image = new Image()
    image.src = url
    await image.decode()
    return image
  } finally { URL.revokeObjectURL(url) }
}
export function paintStory(ctx: CanvasRenderingContext2D, background: HTMLImageElement | HTMLVideoElement, scene: StoryComposition, images: ReadonlyMap<File, HTMLImageElement>) {
  ctx.clearRect(0, 0, 720, 1280)
  ctx.fillStyle = '#171717'
  ctx.fillRect(0, 0, 720, 1280)
  const width = 'videoWidth' in background ? background.videoWidth : background.naturalWidth
  const height = 'videoHeight' in background ? background.videoHeight : background.naturalHeight
  if (!width || !height) return
  const fit = Math.min(720 / width, 1280 / height)
  const w = width * fit, h = height * fit
  ctx.save()
  ctx.filter = storyFilters[scene.filter]
  ctx.drawImage(background, (720 - w) / 2, (1280 - h) / 2, w, h)
  ctx.restore()
  paintStoryLayers(ctx, scene, images)
}

export function paintStoryLayers(ctx: CanvasRenderingContext2D, scene: StoryComposition, images: ReadonlyMap<File, HTMLImageElement>) {
  for (const stroke of scene.strokes) {
    if (!stroke.points.length) continue
    ctx.beginPath()
    ctx.lineCap = 'round'
    ctx.lineJoin = 'round'
    ctx.lineWidth = 9
    ctx.strokeStyle = stroke.color
    ctx.moveTo(stroke.points[0].x, stroke.points[0].y)
    for (const point of stroke.points.slice(1)) ctx.lineTo(point.x, point.y)
    if (stroke.points.length === 1) ctx.lineTo(stroke.points[0].x + .1, stroke.points[0].y)
    ctx.stroke()
  }
  for (const layer of scene.layers) {
    ctx.save()
    ctx.translate(layer.x, layer.y)
    ctx.rotate(layer.rotation * Math.PI / 180)
    ctx.scale(layer.scale, layer.scale)
    if (layer.kind === 'text') {
      const format = layer.format ?? defaultStoryTextFormat
      const font = storyFont(format)
      ctx.font = `${font.weight} ${format.size}px ${font.family}`
      const lines = wrapStoryText(ctx, layer.text)
      const width = Math.max(...lines.map(line => ctx.measureText(line).width), 1)
      const lineHeight = format.size * 1.27
      const height = lines.length * lineHeight
      if (format.background !== 'none') {
        ctx.fillStyle = storyTextBackground(format)
        ctx.beginPath()
        ctx.roundRect(-width / 2 - 12, -height / 2 - 8, width + 24, height + 16, 10)
        ctx.fill()
      }
      ctx.textAlign = format.align
      ctx.textBaseline = 'middle'
      ctx.fillStyle = layer.color
      ctx.shadowColor = '#0008'
      ctx.shadowBlur = format.background === 'none' ? 6 : 0
      const x = format.align === 'left' ? -width / 2 : format.align === 'right' ? width / 2 : 0
      lines.forEach((line, i) => ctx.fillText(line, x, (i - (lines.length - 1) / 2) * lineHeight, 600))
    } else {
      const image = images.get(layer.file)
      if (image) {
        const fit = Math.min(260 / image.naturalWidth, 260 / image.naturalHeight)
        const w = image.naturalWidth * fit, h = image.naturalHeight * fit
        ctx.drawImage(image, -w / 2, -h / 2, w, h)
      }
    }
    ctx.restore()
  }
}
export function layerBounds(ctx: CanvasRenderingContext2D, layer: StoryLayer, images: ReadonlyMap<File, HTMLImageElement>): { w: number; h: number } {
  if (layer.kind === 'text') {
    ctx.save()
    const format = layer.format ?? defaultStoryTextFormat
    const font = storyFont(format)
    ctx.font = `${font.weight} ${format.size}px ${font.family}`
    const lines = wrapStoryText(ctx, layer.text)
    const w = Math.max(64, ...lines.map(line => ctx.measureText(line).width)) + 24
    ctx.restore()
    return { w, h: Math.max(64, lines.length * format.size * 1.27 + 16) }
  }
  const image = images.get(layer.file)
  if (!image) return { w: 260, h: 260 }
  const fit = Math.min(260 / image.naturalWidth, 260 / image.naturalHeight)
  return { w: image.naturalWidth * fit + 16, h: image.naturalHeight * fit + 16 }
}
export function hitLayer(ctx: CanvasRenderingContext2D, scene: StoryComposition, images: ReadonlyMap<File, HTMLImageElement>, x: number, y: number) {
  return [...scene.layers].reverse().find(layer => {
    const angle = -layer.rotation * Math.PI / 180
    const dx = x - layer.x, dy = y - layer.y
    const localX = (dx * Math.cos(angle) - dy * Math.sin(angle)) / layer.scale
    const localY = (dx * Math.sin(angle) + dy * Math.cos(angle)) / layer.scale
    const { w, h } = layerBounds(ctx, layer, images)
    return Math.abs(localX) <= w / 2 && Math.abs(localY) <= h / 2
  })
}
export async function exportStoryComposition(file: File, scene: StoryComposition, signal: AbortSignal): Promise<File> {
  const background = await decodeStoryImage(file)
  const images = new Map<File, HTMLImageElement>()
  await Promise.all(scene.layers.filter(layer => layer.kind === 'image').map(async layer => {
    if (layer.kind === 'image') images.set(layer.file, await decodeStoryImage(layer.file))
  }))
  signal.throwIfAborted()
  const canvas = document.createElement('canvas')
  canvas.width = 720; canvas.height = 1280
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('Canvas unavailable')
  paintStory(ctx, background, scene, images)
  const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, 'image/png'))
  signal.throwIfAborted()
  if (!blob) throw new Error('Image export failed')
  return new File([blob], 'edited-story.png', { type: 'image/png' })
}
