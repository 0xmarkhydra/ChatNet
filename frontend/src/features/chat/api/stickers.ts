import type { ApiRequest } from '@/shared/types/api'
import { safeStickerUrl, type CatalogSticker, type StickerPack } from '../utils/soviStickers'

export type StickerCatalogResponse = {
  packs: StickerPack[]
  favoriteSlugs: string[]
}

export async function fetchStickerPacks(request: ApiRequest): Promise<StickerCatalogResponse> {
  const response = await request('/api/stickers/packs', { method: 'GET' })
  if (!response.ok) throw new Error('Could not load sticker packs')
  const data = await response.json() as Partial<StickerCatalogResponse>
  const packs = Array.isArray(data?.packs)
    ? data.packs.map(pack => ({
        ...pack,
        stickers: Array.isArray(pack.stickers)
          ? pack.stickers.filter(st => Boolean(safeStickerUrl(st.imageUrl)))
          : [],
      }))
    : []
  const favoriteSlugs = Array.isArray(data?.favoriteSlugs)
    ? data.favoriteSlugs.filter((slug): slug is string => typeof slug === 'string')
    : []
  return { packs, favoriteSlugs }
}

export async function fetchStickerSuggestions(
  request: ApiRequest,
  query: string,
  limit = 6,
): Promise<CatalogSticker[]> {
  const params = new URLSearchParams({ q: query.trim().slice(0, 120), limit: String(limit) })
  const response = await request(`/api/stickers/suggest?${params}`, { method: 'GET' })
  if (!response.ok) throw new Error('Could not suggest stickers')
  const data = await response.json() as { items?: CatalogSticker[] }
  return Array.isArray(data?.items)
    ? data.items.filter(st => Boolean(safeStickerUrl(st.imageUrl)))
    : []
}

export async function setStickerFavorite(request: ApiRequest, slug: string, favorite: boolean): Promise<void> {
  const response = await request(`/api/stickers/favorites/${encodeURIComponent(slug)}`, {
    method: favorite ? 'PUT' : 'DELETE',
  })
  if (!response.ok) throw new Error('Could not update favorite sticker')
}
