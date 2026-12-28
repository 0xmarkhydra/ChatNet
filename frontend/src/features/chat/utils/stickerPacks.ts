import type { UiCopyKey } from '@/shared/i18n/locale'

const reactions = [
  ['hello', 'chat.packHello', 'hi chao wave'],
  ['love', 'chat.packLove', 'heart tim yeu'],
  ['laugh', 'chat.packLaugh', 'haha lol funny vui'],
  ['cry', 'chat.packCry', 'sad buon'],
  ['wow', 'chat.packWow', 'shock'],
  ['sleep', 'chat.packSleep', 'zzz good night'],
  ['ok', 'chat.packOk', 'like yes'],
  ['angry', 'chat.packAngry', 'mad gian'],
  ['party', 'chat.packParty', 'congrats happy'],
  ['please', 'chat.packPlease', 'beg xin'],
  ['kiss', 'chat.packKiss', 'love'],
  ['huh', 'chat.packHuh', 'what confused'],
] as const

function pack(id: string, label: UiCopyKey, aliases: string) {
  // Use a separate cache key from the original animated WebPs.
  const suffix = id === 'loops' ? '.gif' : '.webp?still=1'
  const items = reactions.map(([name, mood, words]) => ({
    id: id + '-' + name,
    src: import.meta.env.BASE_URL + 'chat-stickers/v1/' + id + '-' + name + suffix,
    mood,
    keywords: [id, aliases, name, words].join(' '),
  }))
  return { id, label, items }
}

export const stickerPacks = [
  pack('miso', 'chat.packMiso', 'cat meo'),
  pack('mint', 'chat.packMint', 'dino khung long'),
  pack('mochi', 'chat.packMochi', 'rabbit bunny tho'),
  pack('pico', 'chat.packPico', 'penguin chim canh cut'),
]
export const gifPack = pack('loops', 'chat.gif', 'sovo')
export type StickerPack = typeof gifPack
export type PackItem = StickerPack['items'][number]

export function matchesSearch(text: string, query: string) {
  const normalize = (value: string) => value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/đ/g, 'd')
  const keywords = normalize(text)
  return normalize(query.trim()).split(/\s+/).every(word => keywords.includes(word))
}

export type Library = { recent: string[]; favorites: string[] }
const known = new Set(stickerPacks.flatMap(pack => pack.items.map(item => item.id)))
export function isPackStickerFile(name: string) {
  return name.startsWith('sovo-') && name.endsWith('.webp') && known.has(name.slice(5, -5))
}

const gifIds = new Set(gifPack.items.map(item => item.id))
export const isGifId = (id: string) => gifIds.has(id) || /^giphy-[A-Za-z0-9_-]{1,80}$/.test(id)
const validId = (id: unknown): id is string => typeof id === 'string' && (known.has(id) || isGifId(id))

export function readLibrary(key: string): Library {
  try {
    const value = JSON.parse(localStorage.getItem(key) || '{}') as Partial<Library>
    const ids = (items: unknown, max: number) => Array.isArray(items) ? [...new Set(items.filter(validId))].slice(0, max) : []
    return { recent: ids(value.recent, 30), favorites: ids(value.favorites, 100) }
  } catch { return { recent: [], favorites: [] } }
}
