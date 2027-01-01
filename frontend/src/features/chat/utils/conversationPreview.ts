import { isGiphyMedia } from '../api/giphy'

export function stickerPreviewUrl(text: string): string {
  const value = text.trim()
  return !/\s/.test(value) && isGiphyMedia(value) ? value : ''
}

/** Conversation summaries use a marker for catalog stickers. */
export function conversationPreview(text: string, stickerLabel = 'Đã gửi một sticker'): string {
  if (text === '[Sticker]') return stickerLabel
  return stickerPreviewUrl(text) ? 'Đã gửi một sticker' : text
}

export function replyPreview(text: string, stickerLabel = '[Sticker]'): string {
  if (text === '[Sticker]') return stickerLabel
  return stickerPreviewUrl(text) ? '[Sticker]' : text
}
