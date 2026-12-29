import type { PackItem } from '../utils/stickerPacks'

// Upload the original bytes. Canvas re-encoding would drop animation frames.
export async function loadStickerFile(item: PackItem, signal: AbortSignal): Promise<File> {
  const ext = item.src.endsWith('.gif') ? 'gif' : 'webp'
  const type = 'image/' + ext
  const response = await fetch(item.src, { signal, credentials: 'omit' })
  if (!response.ok) throw new Error('Sticker asset unavailable')
  const blob = await response.blob()
  if (!blob.size || blob.type !== type) throw new Error('Invalid sticker asset')
  return new File([blob], 'sovo-' + item.id + '.' + ext, { type })
}
