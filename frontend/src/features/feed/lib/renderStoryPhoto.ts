/** Export the same 9:16 composition as the editor preview. */
export type StoryTextTransform = { x: number; y: number; scale: number; rotation: number }
export const initialStoryTextTransform: StoryTextTransform = { x: 360, y: 640, scale: 1, rotation: 0 }

export async function renderStoryPhoto(file: File, caption: string, signal: AbortSignal, transform: StoryTextTransform = initialStoryTextTransform): Promise<File> {
  const url = URL.createObjectURL(file)
  try {
    const image = new Image()
    image.src = url
    await image.decode()
    signal.throwIfAborted()
    const canvas = document.createElement('canvas')
    canvas.width = 720
    canvas.height = 1280
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('Canvas unavailable')
    ctx.fillStyle = '#000'
    ctx.fillRect(0, 0, 720, 1280)
    const scale = Math.min(720 / image.naturalWidth, 1280 / image.naturalHeight)
    const w = image.naturalWidth * scale, h = image.naturalHeight * scale
    ctx.drawImage(image, (720 - w) / 2, (1280 - h) / 2, w, h)
    ctx.translate(transform.x, transform.y)
    ctx.rotate(transform.rotation * Math.PI / 180)
    ctx.scale(transform.scale, transform.scale)
    ctx.font = 'bold 44px sans-serif'
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillStyle = '#fff'
    ctx.shadowColor = '#000'
    ctx.shadowBlur = 8
    const lines: string[] = []
    for (const paragraph of caption.split('\n')) {
      let line = ''
      for (const char of paragraph) {
        if (ctx.measureText(line + char).width > 600 && line) { lines.push(line); line = '' }
        line += char
      }
      lines.push(line)
    }
    lines.forEach((line, index) => ctx.fillText(line, 0, (index - (lines.length - 1) / 2) * 56, 600))
    const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, 'image/png'))
    signal.throwIfAborted()
    if (!blob) throw new Error('Image export failed')
    return new File([blob], 'edited-story.png', { type: 'image/png' })
  } finally { URL.revokeObjectURL(url) }
}