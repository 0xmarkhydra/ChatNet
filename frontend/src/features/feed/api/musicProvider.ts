export type MusicTrack = {
  id: string; title: string; artist: string; url: string; sourceUrl: string
  license: string; source: string; artwork?: string; downloadUrl?: string; canUse: boolean; devOnly?: boolean; duration?: number; waveform?: number[]
}
export interface MusicProvider {
  search(query: string, signal: AbortSignal): Promise<MusicTrack[]>
  download(track: MusicTrack, signal: AbortSignal): Promise<File>
}
const https = (value: unknown): value is string => typeof value === 'string' && value.startsWith('https://')
const licenseCode = (value: unknown): string => {
  if (typeof value !== 'string') return 'Chưa xác định'
  try {
    const url = new URL(value)
    if (url.hostname !== 'creativecommons.org') return 'Chưa xác định'
    if (url.pathname.startsWith('/publicdomain/zero/')) return 'CC0'
    if (url.pathname.startsWith('/publicdomain/mark/')) return 'PDM'
    const match = url.pathname.match(/^\/licenses\/([a-z-]+)\//)
    return match ? 'CC ' + match[1].toUpperCase() : 'Chưa xác định'
  } catch { return 'Chưa xác định' }
}
function parseWaveform(value: unknown): number[] {
  try {
    const data = typeof value === 'string' ? JSON.parse(value) : value
    if (!Array.isArray(data?.peaks)) return []
    const peaks = data.peaks.slice(0, 10000).filter((v: unknown): v is number => typeof v === 'number' && Number.isFinite(v) && v >= 0)
    const max = Math.max(1, ...peaks)
    return Array.from({ length: Math.min(100, peaks.length) }, (_, i) => {
      const from = Math.floor(i * peaks.length / Math.min(100, peaks.length))
      const to = Math.floor((i + 1) * peaks.length / Math.min(100, peaks.length))
      return Math.max(0, ...peaks.slice(from, to)) / max
    })
  } catch { return [] }
}
export const jamendoMusicProvider: MusicProvider = {
  async search(query, signal) {
    const clientId = (import.meta.env.VITE_JAMENDO_CLIENT_ID as string | undefined)?.trim()
    if (!clientId) throw new Error('Chưa cấu hình Jamendo Client ID (VITE_JAMENDO_CLIENT_ID).')
    const params = new URLSearchParams({ client_id: clientId, format: 'json', limit: '20', audioformat: 'mp32', audiodlformat: 'mp32', include: 'licenses' })
    if (query.trim()) params.set('search', query.trim())
    else params.set('order', 'popularity_week')
    const response = await fetch('https://api.jamendo.com/v3.0/tracks/?' + params, { signal, credentials: 'omit' })
    if (!response.ok) throw new Error('Jamendo không phản hồi (HTTP ' + response.status + ').')
    const data = await response.json() as { headers?: { status?: string; code?: number; error_message?: string }; results?: Record<string, unknown>[] }
    if (data.headers?.status !== 'success') throw new Error('Jamendo: ' + (data.headers?.error_message || 'Không thể tìm nhạc.'))
    return (data.results ?? []).flatMap((item): MusicTrack[] => {
      if (!https(item.audio) || !https(item.shareurl) || typeof item.id !== 'string') return []
      const license = licenseCode(item.license_ccurl)
      const downloadUrl = item.audiodownload_allowed === true && https(item.audiodownload) ? item.audiodownload : undefined
      // Only permit explicit unrestricted licenses; previews alone do not grant synchronization rights.
      const unrestricted = license === 'CC0' || license === 'PDM'
      // Noncommercial dev exports stay local; never allow ND or unknown licenses.
      const devOnly = Boolean(import.meta.env.DEV && downloadUrl && ['CC BY', 'CC BY-SA', 'CC BY-NC', 'CC BY-NC-SA'].includes(license))
      const canUse = Boolean(downloadUrl && (unrestricted || devOnly))
      return [{ id: item.id, title: String(item.name || 'Không tên'), artist: String(item.artist_name || 'Không rõ nghệ sĩ'), url: item.audio, sourceUrl: item.shareurl, source: 'Jamendo', license, artwork: https(item.image) ? item.image : https(item.album_image) ? item.album_image : undefined, downloadUrl, canUse, devOnly, duration: typeof item.duration === 'number' && Number.isFinite(item.duration) ? item.duration : undefined, waveform: parseWaveform(item.waveform) }]
    })
  },
  async download(track, signal) {
    if (!track.canUse || !track.downloadUrl) throw new Error('Bài hát chưa được xác minh quyền ghép vào Story.')
    const response = await fetch(track.downloadUrl, { signal, credentials: 'omit' })
    if (!response.ok) throw new Error('Không tải được nhạc từ nguồn.')
    const reader = response.body?.getReader()
    if (!reader) throw new Error('Nguồn không cung cấp dữ liệu nhạc.')
    const chunks: Uint8Array<ArrayBuffer>[] = []
    let size = 0
    try {
      while (true) {
        const { done, value } = await reader.read()
        if (done) break
        size += value.byteLength
        if (size > 20 * 1024 * 1024) throw new Error('Bài hát vượt quá 20 MB.')
        chunks.push(new Uint8Array(value))
      }
    } finally { await reader.cancel().catch(() => {}); reader.releaseLock() }
    const mime = (response.headers.get('content-type') || '').split(';')[0]
    const ext = ({ 'audio/mpeg': 'mp3', 'audio/ogg': 'ogg', 'application/ogg': 'ogg', 'audio/wav': 'wav', 'audio/x-wav': 'wav', 'audio/flac': 'flac', 'audio/mp4': 'm4a', 'audio/webm': 'webm' } as Record<string,string>)[mime]
    if (!ext || !size) throw new Error('Định dạng nhạc từ nguồn chưa được hỗ trợ.')
    return new File(chunks, track.title.replace(/[\\/:*?"<>|]/g, '_').slice(0, 100) + '.' + ext, { type: mime })
  },
}
export type StoryAudioFormat = 'mp31' | 'mp32'

/** Resolve multiple saved IDs without persisting expiring URLs. Include singles as well as album tracks. */
export async function resolveStoryMusicBatch(trackIds: readonly string[], signal: AbortSignal, format: StoryAudioFormat = 'mp32'): Promise<Map<string, string>> {
  const ids = [...new Set(trackIds.filter(id => /^\d+$/.test(id)))]
  if (!ids.length) return new Map()
  const clientId = (import.meta.env.VITE_JAMENDO_CLIENT_ID as string | undefined)?.trim()
  if (!clientId) throw new Error('Jamendo client ID missing')
  const params = new URLSearchParams({ client_id: clientId, format: 'json', id: ids.join('+'), type: 'single+albumtrack', limit: String(ids.length), audioformat: format })
  const response = await fetch('https://api.jamendo.com/v3.0/tracks/?' + params, { signal, credentials: 'omit' })
  if (!response.ok) throw new Error('Jamendo HTTP ' + response.status)
  const data = await response.json() as { headers?: { status?: string; code?: number }; results?: { id?: string; audio?: string }[] }
  if (data.headers?.status !== 'success') throw new Error('Jamendo API ' + (data.headers?.code ?? 'unknown'))
  const result = new Map<string, string>()
  const requested = new Set(ids)
  for (const track of data.results ?? []) {
    const id = String(track.id)
    if (requested.has(id) && https(track.audio)) result.set(id, track.audio)
  }
  return result
}

export async function resolveStoryMusic(trackId: string, signal: AbortSignal): Promise<string> {
  const url = (await resolveStoryMusicBatch([trackId], signal)).get(trackId)
  if (!url) throw new Error('Jamendo track unavailable')
  return url
}
