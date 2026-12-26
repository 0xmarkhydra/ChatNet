export type StickerKind = 'sticker' | 'meme'

export type CatalogSticker = {
  slug: string
  packSlug: string
  kind: StickerKind
  group: string
  imageUrl: string
  memeViUrl?: string
  labels: Record<string, string>
  keywords: string
  width: number
  height: number
  sortOrder: number
  favorite?: boolean
}

export type StickerPack = {
  slug: string
  name: Record<string, string>
  coverUrl: string
  isOfficial: boolean
  sortOrder: number
  stickers: CatalogSticker[]
}

const s = (
  slug: string,
  kind: StickerKind,
  group: string,
  labels: Record<string, string>,
  keywords: string,
  sortOrder: number,
): CatalogSticker => ({
  slug,
  packSlug: 'sovi',
  kind,
  group,
  imageUrl: `/stickers/sovi/clean/${slug}.webp`,
  ...(kind === 'meme' ? { memeViUrl: `/stickers/sovi/meme-vi/${slug}.webp` } : {}),
  labels,
  keywords,
  width: 384,
  height: 384,
  sortOrder,
})

export const soviFallbackPack: StickerPack = {
  slug: 'sovi',
  name: {
    vi: 'Sovi — Sovo gốc',
    en: 'Sovi — Sovo Originals',
    zh: 'Sovi — Sovo 原创',
    ja: 'Sovi — Sovo オリジナル',
    ko: 'Sovi — Sovo 오리지널',
  },
  coverUrl: '/stickers/sovi/clean/sovi-hi.webp',
  isOfficial: true,
  sortOrder: 10,
  stickers: [
    s('sovi-hi', 'sticker', 'core', { vi: 'Chào nhé', en: 'Wave hello', zh: '你好', ja: 'やあ', ko: '안녕' }, 'chao hi hello wave xin chao', 1),
    s('sovi-love', 'sticker', 'core', { vi: 'Thương quá', en: 'Heart hug', zh: '比心', ja: 'だいすき', ko: '사랑해' }, 'thuong yeu love heart tim hug', 2),
    s('sovi-laugh', 'sticker', 'core', { vi: 'Cười xỉu', en: 'Laughing hard', zh: '笑哭', ja: '大爆笑', ko: '빵터짐' }, 'cuoi xiu haha laugh lol', 3),
    s('sovi-ok', 'sticker', 'core', { vi: 'Ổn áp', en: 'Cool OK', zh: '没问题', ja: 'オッケー', ko: '오케이' }, 'ok on ap cool thumbs up duoc', 4),
    s('sovi-shock', 'sticker', 'moods', { vi: 'Hả? Sốc!', en: 'Shocked', zh: '震惊', ja: 'えっ！', ko: '헉!' }, 'ha soc shock wow omg bat ngo', 5),
    s('sovi-cry', 'sticker', 'moods', { vi: 'Buồn khóc', en: 'Waterfall cry', zh: '大哭', ja: '号泣', ko: '엉엉' }, 'buon khoc cry sad tear', 6),
    s('sovi-sleepy', 'sticker', 'moods', { vi: 'Buồn ngủ', en: 'Sleepy', zh: '困了', ja: 'おやすみ', ko: '졸려' }, 'buon ngu sleep zzz met', 7),
    s('sovi-angry', 'sticker', 'moods', { vi: 'Dỗi rồi', en: 'Grumpy puff', zh: '生气了', ja: 'プンプン', ko: '삐짐' }, 'doi gian angry grumpy mad', 8),
    s('sovi-coffee', 'sticker', 'lifestyle', { vi: 'Cà phê tỉnh ngủ', en: 'Iced phin coffee', zh: '越南冰咖啡', ja: 'ベトナムコーヒー', ko: '아이스커피' }, 'ca phe phin coffee sua da tinh ngu', 9),
    s('sovi-translate', 'sticker', 'lifestyle', { vi: 'Đang dịch AI', en: 'AI translating', zh: 'AI翻译中', ja: 'AI翻訳中', ko: 'AI 번역 중' }, 'dich ai translate headphone sovo', 10),
    s('sovi-travel', 'sticker', 'lifestyle', { vi: 'Đi du lịch thôi', en: 'Let us travel', zh: '去旅行吧', ja: '旅に出よう', ko: '여행 가자' }, 'du lich travel passport non la di choi', 11),
    s('sovi-party', 'sticker', 'lifestyle', { vi: 'Chúc mừng', en: 'Celebrate', zh: '庆祝', ja: 'おめでとう', ko: '축하해' }, 'chuc mung party confetti celebrate', 12),
    s('sovi-typing', 'sticker', 'social', { vi: 'Đang gõ...', en: 'Typing fast', zh: '正在输入', ja: '入力中…', ko: '입력 중…' }, 'dang go typing phone rep nhan tin', 13),
    s('sovi-clap', 'sticker', 'social', { vi: 'Quá đỉnh', en: 'Applause', zh: '太棒了', ja: '拍手', ko: '박수' }, 'qua dinh vo tay clap applause', 14),
    s('sovi-shy', 'sticker', 'social', { vi: 'Ngại quá', en: 'Blushing shy', zh: '害羞', ja: '照れる', ko: '부끄러워' }, 'ngai qua shy blush xau ho', 15),
    s('sovi-cheers', 'sticker', 'social', { vi: 'Cạn ly', en: 'Boba cheers', zh: '干杯', ja: '乾杯', ko: '짠!' }, 'can ly tra sua boba cheers', 16),
    s('meme-this-is-fine', 'meme', 'meme-classic', { vi: 'Mọi chuyện vẫn ổn', en: 'This is fine', zh: '一切都还好', ja: '大丈夫だよ', ko: '괜찮아' }, 'moi chuyen van on fine fire coffee meme', 17),
    s('meme-brain-lag', 'meme', 'meme-classic', { vi: 'Não lag', en: 'Brain loading', zh: '大脑卡住了', ja: '脳がフリーズ', ko: '뇌 정지' }, 'nao lag loading lag brain dizzy meme', 18),
    s('meme-dramatic-zoom', 'meme', 'meme-classic', { vi: 'Nghi ngờ', en: 'Suspicious', zh: '有点可疑', ja: '怪しいぞ', ko: '수상한데' }, 'nghi ngo ua sus detective kinh lup meme', 19),
    s('meme-mind-blown', 'meme', 'meme-classic', { vi: 'Giác ngộ', en: 'Enlightened', zh: '悟了', ja: '悟りを開いた', ko: '깨달음' }, 'giac ngo galaxy brain cosmic mind blown meme', 20),
    s('meme-waiting-forever', 'meme', 'meme-viet', { vi: 'Đợi mòn mỏi', en: 'Waiting forever', zh: '等得好苦', ja: '待ちくたびれた', ko: '하염없이 대기' }, 'doi mon moi chua thay rep waiting seen meme', 21),
    s('meme-take-my-money', 'meme', 'meme-viet', { vi: 'Chốt đơn!', en: 'Take my coins', zh: '买它！', ja: '即買い！', ko: '당장 사!' }, 'chot don mua tien coins shopping money meme', 22),
    s('meme-no-more-work', 'meme', 'meme-viet', { vi: 'Hết cứu', en: 'Melted done', zh: '没救了', ja: 'もう無理…', ko: '녹아내림' }, 'het cuu tan chay mochi tired surrender meme', 23),
    s('meme-flex-rich', 'meme', 'meme-viet', { vi: 'Kính ngầu / Flex', en: 'Deal with it', zh: '稳得很', ja: '余裕だね', ko: '여유만만' }, 'kinh ngau flex cool sunglasses deal meme', 24),
  ],
}

export function safeStickerUrl(url: string | undefined): string | null {
  if (!url) return null
  if (url.startsWith('/stickers/') && !url.includes('..')) return url
  try {
    const parsed = new URL(url)
    return parsed.protocol === 'https:' ? parsed.toString() : null
  } catch {
    return null
  }
}

export function resolveStickerLabel(sticker: CatalogSticker, locale: string): string {
  const short = locale.split('-')[0] || 'vi'
  return sticker.labels[short] || sticker.labels.vi || sticker.labels.en || sticker.slug
}

export function resolveStickerImage(sticker: CatalogSticker, memeCaptionVi: boolean): string {
  if (memeCaptionVi && sticker.memeViUrl) {
    const safe = safeStickerUrl(sticker.memeViUrl)
    if (safe) return safe
  }
  return safeStickerUrl(sticker.imageUrl) || `/stickers/sovi/clean/${sticker.slug}.webp`
}

const normalize = (value: string) =>
  value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/đ/g, 'd')

export function matchCatalogSticker(sticker: CatalogSticker, query: string): boolean {
  const needle = normalize(query.trim())
  if (!needle) return true
  const haystack = [sticker.slug, sticker.keywords, ...Object.values(sticker.labels)].join(' ')
  return normalize(haystack).includes(needle)
}

export async function fetchStickerFile(url: string, slug: string): Promise<File> {
  const safe = safeStickerUrl(url)
  if (!safe) throw new Error('Invalid sticker URL')
  const response = await fetch(safe, { credentials: safe.startsWith('/') ? 'same-origin' : 'omit' })
  if (!response.ok) throw new Error('Sticker fetch failed')
  const blob = await response.blob()
  const mime = blob.type && blob.type.startsWith('image/') ? blob.type : 'image/webp'
  const ext = mime === 'image/png' ? 'png' : 'webp'
  return new File([blob], `${slug}.${ext}`, { type: mime })
}
