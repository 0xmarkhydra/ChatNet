export type GiphyKind = 'gifs' | 'stickers'
export type GiphyItem = { id: string; title: string; preview: string; url: string; stillPreview?: string; stillUrl?: string }
export type GiphyPage = { items: GiphyItem[]; nextOffset: number | null }

export const giphyConfigured = Boolean(import.meta.env.VITE_GIPHY_API_KEY)
const validId = (id: unknown): id is string => typeof id === 'string' && /^[A-Za-z0-9_-]{1,80}$/.test(id)

export function isGiphyMedia(value: string): boolean {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' && !url.username && !url.password && !url.port &&
      /^(?:media[0-9]*|i)\.giphy\.com$/.test(url.hostname) && /\.gif$/.test(url.pathname)
  } catch { return false }
}

type ResponseData = { data?: { id: string; title: string; images?: { fixed_width_small?: { url?: string }; original?: { url?: string }; fixed_width_small_still?: { url?: string }; original_still?: { url?: string } } }[]; pagination?: { total_count?: number; count?: number; offset?: number } }

export function parseGiphyItems(result: ResponseData): GiphyItem[] {
  return (Array.isArray(result.data) ? result.data : []).flatMap(item => {
    const preview = item.images?.fixed_width_small?.url
    const url = item.images?.original?.url
    const stillPreview = item.images?.fixed_width_small_still?.url
    const stillUrl = item.images?.original_still?.url
    return validId(item.id) && preview && url && isGiphyMedia(preview) && isGiphyMedia(url)
      ? [{ id: item.id, title: item.title || 'GIPHY', preview, url, ...(stillPreview && stillUrl && isGiphyMedia(stillPreview) && isGiphyMedia(stillUrl) ? { stillPreview, stillUrl } : {}) }] : []
  })
}

async function requestGiphy(path: string, params: URLSearchParams, signal: AbortSignal): Promise<ResponseData> {
  const key = import.meta.env.VITE_GIPHY_API_KEY
  if (!key) throw new Error('Chưa cấu hình API key GIPHY')
  params.set('api_key', key)
  params.set('rating', 'g')
  const response = await fetch('https://api.giphy.com/v1/' + path + '?' + params, { signal, credentials: 'omit', cache: 'no-store', referrerPolicy: 'no-referrer' })
  if (!response.ok) throw new Error(response.status === 429 ? 'Đã vượt giới hạn GIPHY. Vui lòng thử lại sau.' : 'Không thể tải kho GIPHY.')
  return await response.json() as ResponseData
}

export async function searchGiphyPage(kind: GiphyKind, query: string, signal: AbortSignal, offset = 0): Promise<GiphyPage> {
  const q = Array.from(query.trim()).slice(0, 50).join('')
  const params = new URLSearchParams({ limit: '24', offset: String(offset), lang: 'vi' })
  if (q) params.set('q', q)
  const result = await requestGiphy(kind + '/' + (q ? 'search' : 'trending'), params, signal)
  const count = result.pagination?.count ?? result.data?.length ?? 0
  const next = offset + count
  const total = result.pagination?.total_count
  return { items: parseGiphyItems(result), nextOffset: count > 0 && next <= 4999 && (total === undefined ? count === 24 : next < total) ? next : null }
}

export async function searchGiphy(kind: GiphyKind, query: string, signal: AbortSignal): Promise<GiphyItem[]> {
  return (await searchGiphyPage(kind, query, signal)).items
}

// Persist only provider IDs in the personal library; resolve fresh metadata on open.
export async function getGiphyByIds(ids: string[], signal: AbortSignal): Promise<GiphyItem[]> {
  const valid = [...new Set(ids.filter(validId))].slice(0, 100)
  if (!valid.length) return []
  const result = await requestGiphy('gifs', new URLSearchParams({ ids: valid.join(',') }), signal)
  const byId = new Map(parseGiphyItems(result).map(item => [item.id, item]))
  return valid.flatMap(id => { const item = byId.get(id); return item ? [item] : [] })
}
