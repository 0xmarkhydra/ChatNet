export const PASSPORT_MATERIALS = ['leather', 'fabric', 'plastic'] as const
export type PassportMaterial = typeof PASSPORT_MATERIALS[number]

export const PASSPORT_FOILS = ['sky', 'gold', 'rose', 'emerald'] as const
export type PassportFoil = typeof PASSPORT_FOILS[number]

export type PassportStickerTarget = 'cover' | 'identity'

export type PassportStickerPlacement = {
  id: string
  url: string
  target: PassportStickerTarget
  x: number
  y: number
  scale: number
  rotate: number
}

export type PassportAppearance = {
  designId: string | null
  material: PassportMaterial
  foil: PassportFoil
  tagline: string
  stickers: PassportStickerPlacement[]
}

export const MAX_PASSPORT_STICKERS = 8
export const MAX_PASSPORT_TAGLINE = 40

export const DEFAULT_PASSPORT_APPEARANCE: PassportAppearance = {
  designId: null,
  material: 'leather',
  foil: 'sky',
  tagline: '',
  stickers: [],
}

export const FOIL_GRADIENTS: Record<PassportFoil, string> = {
  sky: 'bg-[radial-gradient(circle_at_var(--shine,var(--front-x,30%))_35%,var(--color-white),var(--color-sky-200)_30%,var(--color-blue-400)_65%,var(--color-slate-300))]',
  gold: 'bg-[radial-gradient(circle_at_var(--shine,var(--front-x,30%))_35%,var(--color-amber-50),var(--color-amber-200)_32%,var(--color-amber-500)_68%,var(--color-amber-800))]',
  rose: 'bg-[radial-gradient(circle_at_var(--shine,var(--front-x,30%))_35%,var(--color-rose-50),var(--color-rose-200)_32%,var(--color-pink-400)_68%,var(--color-rose-700))]',
  emerald: 'bg-[radial-gradient(circle_at_var(--shine,var(--front-x,30%))_35%,var(--color-emerald-50),var(--color-teal-200)_32%,var(--color-emerald-500)_68%,var(--color-teal-800))]',
}

export const FOIL_SWATCH: Record<PassportFoil, string> = {
  sky: 'bg-linear-to-br from-sky-100 via-blue-400 to-slate-300',
  gold: 'bg-linear-to-br from-amber-100 via-amber-400 to-amber-700',
  rose: 'bg-linear-to-br from-rose-100 via-pink-400 to-rose-700',
  emerald: 'bg-linear-to-br from-emerald-100 via-teal-400 to-emerald-700',
}

const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v)

const clamp = (n: number, min: number, max: number) => Math.max(min, Math.min(max, n))

export function isSafePassportStickerUrl(url: unknown): url is string {
  return typeof url === 'string' &&
    url.startsWith('/stickers/') &&
    !url.includes('..') &&
    url.length <= 160 &&
    (url.endsWith('.webp') || url.endsWith('.png'))
}

export function normalizePassportTagline(raw: string): string {
  return raw.replace(/\s+/g, ' ').trim().slice(0, MAX_PASSPORT_TAGLINE)
}

export function parsePassportAppearance(raw: unknown): PassportAppearance | undefined {
  if (!isRecord(raw)) return undefined
  const designId = typeof raw.designId === 'string' && /^[0-9]{2}$/.test(raw.designId) ? raw.designId : null
  const material = PASSPORT_MATERIALS.find(m => m === raw.material) ?? 'leather'
  const foil = PASSPORT_FOILS.find(f => f === raw.foil) ?? 'sky'
  const tagline = typeof raw.tagline === 'string' ? normalizePassportTagline(raw.tagline) : ''
  const seen = new Set<string>()
  const stickers: PassportStickerPlacement[] = []
  if (Array.isArray(raw.stickers)) {
    for (const item of raw.stickers) {
      if (stickers.length >= MAX_PASSPORT_STICKERS || !isRecord(item)) continue
      const id = typeof item.id === 'string' ? item.id.trim() : ''
      if (!/^[a-zA-Z0-9_-]{1,32}$/.test(id) || seen.has(id)) continue
      if (!isSafePassportStickerUrl(item.url)) continue
      const target: PassportStickerTarget = item.target === 'identity' ? 'identity' : 'cover'
      const x = typeof item.x === 'number' && Number.isFinite(item.x) ? clamp(item.x, 8, 92) : 50
      const y = typeof item.y === 'number' && Number.isFinite(item.y) ? clamp(item.y, 8, 92) : 50
      const scale = typeof item.scale === 'number' && Number.isFinite(item.scale) ? clamp(item.scale || 1, 0.6, 1.6) : 1
      const rotate = typeof item.rotate === 'number' && Number.isFinite(item.rotate) ? clamp(item.rotate, -45, 45) : 0
      seen.add(id)
      stickers.push({ id, url: item.url, target, x, y, scale, rotate })
    }
  }
  return { designId, material, foil, tagline, stickers }
}

export function createPassportStickerId(): string {
  return `ps-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`
}
