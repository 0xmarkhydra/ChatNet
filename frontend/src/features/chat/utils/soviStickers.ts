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
  suggestPhrases?: string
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
  packSlug: string,
  slug: string,
  kind: StickerKind,
  group: string,
  labels: Record<string, string>,
  keywords: string,
  suggestPhrases: string,
  sortOrder: number,
  hasViVariant = false,
): CatalogSticker => ({
  slug,
  packSlug,
  kind,
  group,
  imageUrl: `/stickers/sovi/clean/${slug}.webp`,
  ...(kind === 'meme' || hasViVariant ? { memeViUrl: `/stickers/sovi/meme-vi/${slug}.webp` } : {}),
  labels,
  keywords,
  suggestPhrases,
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
    s('sovi', 'sovi-hi', 'sticker', 'core', { vi: 'Chào nhé', en: 'Wave hello', zh: '你好', ja: 'やあ', ko: '안녕' }, 'chao hi hello wave xin chao', 'chao,xin chao,hi,hello,helo,yo,hey', 1),
    s('sovi', 'sovi-love', 'sticker', 'core', { vi: 'Thương quá', en: 'Heart hug', zh: '比心', ja: 'だいすき', ko: '사랑해' }, 'thuong yeu love heart tim hug', 'thuong,yeu,love,tym,tim,iu,thich', 2),
    s('sovi', 'sovi-laugh', 'sticker', 'core', { vi: 'Cười xỉu', en: 'Laughing hard', zh: '笑哭', ja: '大爆笑', ko: '빵터짐' }, 'cuoi xiu haha laugh lol', 'cuoi,haha,hihi,lol,lmao,xiu,buon cuoi', 3),
    s('sovi', 'sovi-ok', 'sticker', 'core', { vi: 'Ổn áp', en: 'Cool OK', zh: '没问题', ja: 'オッケー', ko: '오케이' }, 'ok on ap cool thumbs up duoc', 'ok,oke,okay,on ap,duoc,nhat tri,chuan', 4),
    s('sovi', 'sovi-shock', 'sticker', 'moods', { vi: 'Hả? Sốc!', en: 'Shocked', zh: '震惊', ja: 'えっ！', ko: '헉!' }, 'ha soc shock wow omg bat ngo', 'ha,soc,wow,omg,bat ngo,troi oi,vai', 5),
    s('sovi', 'sovi-cry', 'sticker', 'moods', { vi: 'Buồn khóc', en: 'Waterfall cry', zh: '大哭', ja: '号泣', ko: '엉엉' }, 'buon khoc cry sad tear', 'buon,khoc,huhu,sad,cry,tui than', 6),
    s('sovi', 'sovi-sleepy', 'sticker', 'moods', { vi: 'Buồn ngủ', en: 'Sleepy', zh: '困了', ja: 'おやすみ', ko: '졸려' }, 'buon ngu sleep zzz met', 'buon ngu,ngu,sleep,zzz,ngap,met', 7),
    s('sovi', 'sovi-angry', 'sticker', 'moods', { vi: 'Dỗi rồi', en: 'Grumpy puff', zh: '生气了', ja: 'プンプン', ko: '삐짐' }, 'doi gian angry grumpy mad', 'doi,gian,buc,angry,tuc,met moi', 8),
    s('sovi', 'sovi-coffee', 'sticker', 'lifestyle', { vi: 'Cà phê tỉnh ngủ', en: 'Iced phin coffee', zh: '越南冰咖啡', ja: 'ベトナムコーヒー', ko: '아이스커피' }, 'ca phe phin coffee sua da tinh ngu', 'ca phe,coffee,cafe,cf,phin,tinh ngu,sang', 9),
    s('sovi', 'sovi-translate', 'sticker', 'lifestyle', { vi: 'Đang dịch AI', en: 'AI translating', zh: 'AI翻译中', ja: 'AI翻訳中', ko: 'AI 번역 중' }, 'dich ai translate headphone sovo', 'dich,translate,ai,phien dich,ngon ngu', 10),
    s('sovi', 'sovi-travel', 'sticker', 'lifestyle', { vi: 'Đi du lịch thôi', en: 'Let us travel', zh: '去旅行吧', ja: '旅に出よう', ko: '여행 가자' }, 'du lich travel passport non la di choi', 'du lich,travel,di choi,ho chieu,passport,bay', 11),
    s('sovi', 'sovi-party', 'sticker', 'lifestyle', { vi: 'Chúc mừng', en: 'Celebrate', zh: '庆祝', ja: 'おめでとう', ko: '축하해' }, 'chuc mung party confetti celebrate', 'chuc mung,party,confetti,vui qua,mung,snvv', 12),
    s('sovi', 'sovi-typing', 'sticker', 'social', { vi: 'Đang gõ...', en: 'Typing fast', zh: '正在输入', ja: '入力中…', ko: '입력 중…' }, 'dang go typing phone rep nhan tin', 'dang go,nhan tin,rep,typing,cho ti', 13),
    s('sovi', 'sovi-clap', 'sticker', 'social', { vi: 'Quá đỉnh', en: 'Applause', zh: '太棒了', ja: '拍手', ko: '박수' }, 'qua dinh vo tay clap applause', 'qua dinh,vo tay,clap,gioi qua,xuat sac,hay', 14),
    s('sovi', 'sovi-shy', 'sticker', 'social', { vi: 'Ngại quá', en: 'Blushing shy', zh: '害羞', ja: '照れる', ko: '부끄러워' }, 'ngai qua shy blush xau ho', 'ngai,xau ho,shy,do mat,khen', 15),
    s('sovi', 'sovi-cheers', 'sticker', 'social', { vi: 'Cạn ly', en: 'Boba cheers', zh: '干杯', ja: '乾杯', ko: '짠!' }, 'can ly tra sua boba cheers', 'can ly,tra sua,boba,cheers,uong,dzo', 16),
    s('sovi', 'meme-this-is-fine', 'meme', 'meme-classic', { vi: 'Mọi chuyện vẫn ổn', en: 'This is fine', zh: '一切都还好', ja: '大丈夫だよ', ko: '괜찮아' }, 'moi chuyen van on fine fire coffee meme', 'van on,on ma,khong sao,this is fine,chay', 17),
    s('sovi', 'meme-brain-lag', 'meme', 'meme-classic', { vi: 'Não lag', en: 'Brain loading', zh: '大脑卡住了', ja: '脳がフリーズ', ko: '뇌 정지' }, 'nao lag loading lag brain dizzy meme', 'nao lag,lag,loading,do may,khong hieu,lu', 18),
    s('sovi', 'meme-dramatic-zoom', 'meme', 'meme-classic', { vi: 'Nghi ngờ', en: 'Suspicious', zh: '有点可疑', ja: '怪しいぞ', ko: '수상한데' }, 'nghi ngo ua sus detective kinh lup meme', 'nghi ngo,sus,dang ngo,soi,check var', 19),
    s('sovi', 'meme-mind-blown', 'meme', 'meme-classic', { vi: 'Giác ngộ', en: 'Enlightened', zh: '悟了', ja: '悟りを開いた', ko: '깨달음' }, 'giac ngo galaxy brain cosmic mind blown meme', 'giac ngo,ngo ra,hieu roi,chan ly,mind blown', 20),
    s('sovi', 'meme-waiting-forever', 'meme', 'meme-viet', { vi: 'Đợi mòn mỏi', en: 'Waiting forever', zh: '等得好苦', ja: '待ちくたびれた', ko: '하염없이 대기' }, 'doi mon moi chua thay rep waiting seen meme', 'doi,cho,seen,khong rep,mon moi,waiting', 21),
    s('sovi', 'meme-take-my-money', 'meme', 'meme-viet', { vi: 'Chốt đơn!', en: 'Take my coins', zh: '买它！', ja: '即買い！', ko: '당장 사!' }, 'chot don mua tien coins shopping money meme', 'chot don,mua,tien,sale,shopping,order', 22),
    s('sovi', 'meme-no-more-work', 'meme', 'meme-viet', { vi: 'Hết cứu', en: 'Melted done', zh: '没救了', ja: 'もう無理…', ko: '녹아내림' }, 'het cuu tan chay mochi tired surrender meme', 'het cuu,bo cuoc,tan chay,met qua,chiu', 23),
    s('sovi', 'meme-flex-rich', 'meme', 'meme-viet', { vi: 'Kính ngầu / Flex', en: 'Deal with it', zh: '稳得很', ja: '余裕だね', ko: '여유만만' }, 'kinh ngau flex cool sunglasses deal meme', 'flex,ngau,chill,khong lo,cool,deal', 24),
  ],
}

export const defaultStickerPacks: StickerPack[] = [
  soviFallbackPack,
  {
    slug: 'sovi-work',
    name: { vi: 'Đi làm & Deadline', en: 'Work & Deadlines', zh: '职场与赶工', ja: 'お仕事・締切', ko: '직장 & 마감' },
    coverUrl: '/stickers/sovi/clean/work-yes-boss.webp',
    isOfficial: true,
    sortOrder: 20,
    stickers: [
      s('sovi-work', 'work-yes-boss', 'sticker', 'office', { vi: 'Dạ sếp!', en: 'Yes boss!', zh: '收到老板', ja: '了解です！', ko: '네 알겠습니다' }, 'da sep em nhan roger boss ok clipboard', 'da sep,sep,em nhan,ro roi,yes boss,nhan viec,da a', 1, true),
      s('sovi-work', 'work-deadline', 'sticker', 'office', { vi: 'Chạy deadline', en: 'Deadline rush', zh: '赶截止期', ja: '締切ダッシュ', ko: '마감 돌진' }, 'chay deadline laptop gap work rush', 'deadline,gap,chay deadline,lam viec,task,urgent', 2, true),
      s('sovi-work', 'work-lunch', 'sticker', 'office', { vi: 'Cơm trưa nào', en: 'Lunch time', zh: '吃午饭啦', ja: 'ランチだー', ko: '점심 먹자' }, 'com trua an com lunch rice chopsticks', 'com trua,an trua,an com,lunch,nghi trua', 3),
      s('sovi-work', 'work-clock-out', 'sticker', 'office', { vi: 'Tan làm thôi!', en: 'Clocking out!', zh: '下班啦！', ja: '退勤！', ko: '퇴근!' }, 'tan lam ve thoi di ve clock out sunset', 'tan lam,tan ca,ve thoi,di ve,clock out,ve nha', 4, true),
      s('sovi-work', 'work-ot-night', 'sticker', 'office', { vi: 'OT xuyên đêm', en: 'Late-night OT', zh: '熬夜加班', ja: '深夜残業', ko: '야근 중' }, 'ot tang ca thuc khuya overtime night coffee', 'ot,tang ca,thuc khuya,xuyen dem,overtime,lam dem', 5),
      s('sovi-work', 'work-meeting', 'sticker', 'office', { vi: 'Họp nữa hả?', en: 'Another meeting?', zh: '又要开会？', ja: 'また会議？', ko: '또 회의야?' }, 'hop meeting lich calendar alarm clock', 'hop,meeting,hop nua,lich hop,alarm', 6),
      s('sovi-work', 'work-payday', 'sticker', 'office', { vi: 'Lương về rồi!', en: 'Payday!', zh: '发工资啦！', ja: '給料日！', ko: '월급날!' }, 'luong ve ting ting payday coins salary money', 'luong,luong ve,ting ting,payday,co tien,thuong', 7, true),
      s('sovi-work', 'work-kpi-down', 'sticker', 'office', { vi: 'Xỉu vì KPI', en: 'KPI knockout', zh: 'KPI 崩溃', ja: 'KPIで気絶', ko: 'KPI 멘붕' }, 'kpi xiu down chart dizzy exhausted work', 'kpi,ap luc,doanh so,xuong,xiu,bao cao', 8),
    ],
  },
  {
    slug: 'sovi-slang',
    name: { vi: 'Trend TikTok', en: 'TikTok Trends', zh: '热梗潮流', ja: 'トレンド反応', ko: '트렌드 반응' },
    coverUrl: '/stickers/sovi/clean/slang-alo.webp',
    isOfficial: true,
    sortOrder: 30,
    stickers: [
      s('sovi-slang', 'slang-alo', 'sticker', 'tiktok', { vi: 'Ủa alo?', en: 'Wait what?', zh: '啥情况？', ja: 'え、なに？', ko: '어라 뭐지?' }, 'ua alo gi vay what phone question', 'ua alo,alo,ua,gi vay,chuyen gi,wait what,la sao', 9, true),
      s('sovi-slang', 'slang-slay', 'sticker', 'tiktok', { vi: 'Đỉnh nóc!', en: 'Total slay', zh: '太绝了！', ja: '神ってる！', ko: '완전 최고!' }, 'dinh noc slay crown queen king tiktok trend', 'dinh noc,slay,kich tran,qua dinh,xinh qua,dep qua,peak', 10, true),
      s('sovi-slang', 'slang-cringe', 'sticker', 'tiktok', { vi: 'Rợn da gà', en: 'Big cringe', zh: '尴尬了', ja: 'うわぁ…', ko: '오글거려' }, 'cringe ron da ga ngai giong awkward', 'cringe,ron,so qua,que,ngai gium,ky cuc', 11),
      s('sovi-slang', 'slang-sip-tea', 'sticker', 'tiktok', { vi: 'Hóng biến', en: 'Sipping tea', zh: '吃瓜看戏', ja: 'お茶して見学', ko: '팝콘각' }, 'hong bien uong tra drama tea gossip', 'hong,hong bien,drama,uong tra,ke nghe,co bien,tea', 12, true),
      s('sovi-slang', 'slang-facepalm', 'sticker', 'tiktok', { vi: 'Bó tay luôn', en: 'Facepalm', zh: '无语了', ja: 'お手上げ', ko: '할 말이 없다' }, 'bo tay facepalm chiu thua thua roi', 'bo tay,can loi,chiu,facepalm,thua', 13),
      s('sovi-slang', 'slang-tease', 'sticker', 'tiktok', { vi: 'Cà khịa', en: 'Cheeky wink', zh: '调皮一下', ja: 'ニヤリ', ko: '장난기' }, 'ca khia wink cheeky tease smirk playful', 'ca khia,khia,troll,gheu,dua thoi,hehe', 14),
      s('sovi-slang', 'slang-rofl', 'sticker', 'tiktok', { vi: 'Cười lăn lộn', en: 'ROFL', zh: '笑到打滚', ja: '腹筋崩壊', ko: '데굴데굴' }, 'cuoi lan lon rofl haha belly laugh stars', 'cuoi lan,rofl,hahaha,dau bung,mac cuoi,hai qua', 15),
      s('sovi-slang', 'slang-ten-points', 'sticker', 'tiktok', { vi: '10 điểm!', en: '10/10 stars', zh: '满分！', ja: '10点満点！', ko: '10점 만점!' }, '10 diem tuyet voi star medal perfect', '10 diem,muoi diem,10/10,khong co nhung,tuyet voi,perfect', 16, true),
    ],
  },
  {
    slug: 'sovi-love',
    name: { vi: 'Đôi lứa & Cưng', en: 'Sweet & Love', zh: '甜蜜恋爱', ja: 'ラブ・きゅん', ko: '달콤한 사랑' },
    coverUrl: '/stickers/sovi/clean/love-kiss.webp',
    isOfficial: true,
    sortOrder: 40,
    stickers: [
      s('sovi-love', 'love-miss-you', 'sticker', 'love', { vi: 'Nhớ quá đi', en: 'Miss you', zh: '好想你', ja: '会いたいな', ko: '보고 싶어' }, 'nho qua miss you cloud heart dream', 'nho,nho qua,nho em,nho anh,miss you,miss u', 17),
      s('sovi-love', 'love-kiss', 'sticker', 'love', { vi: 'Hôn gió nè', en: 'Blowing kiss', zh: '飞吻给你', ja: '投げキッス', ko: '손키스' }, 'hon gio kiss love heart moah', 'hon,hun,kiss,moah,chut,yeu qua', 18),
      s('sovi-love', 'love-hug', 'sticker', 'love', { vi: 'Ôm cái nào', en: 'Big hug', zh: '抱抱你', ja: 'ぎゅっ', ko: '안아줘' }, 'om cai hug arms open warm cozy', 'om,om cai,hug,an ui,thuong nha', 19),
      s('sovi-love', 'love-flower', 'sticker', 'love', { vi: 'Làm lành nha', en: 'Peace flowers', zh: '和好吧', ja: '仲直りしよう', ko: '화해하자' }, 'lam lanh hoa bouquet flower sorry cute', 'lam lanh,tang hoa,hoa ne,het gian,sorry babe', 20),
    ],
  },
  {
    slug: 'sovi-daily',
    name: { vi: 'Hằng ngày', en: 'Everyday Chat', zh: '日常问候', ja: '毎日スタンプ', ko: '일상 인사' },
    coverUrl: '/stickers/sovi/clean/daily-hungry.webp',
    isOfficial: true,
    sortOrder: 50,
    stickers: [
      s('sovi-daily', 'daily-hungry', 'sticker', 'daily', { vi: 'Đói bụng quá', en: 'So hungry', zh: '好饿啊', ja: 'お腹すいた', ko: '배고파' }, 'doi bung an gi mi pho noodle hungry', 'doi,doi bung,an gi,them an,mi,pho,bun,hungry', 21),
      s('sovi-daily', 'daily-thanks', 'sticker', 'daily', { vi: 'Cảm ơn nhiều', en: 'Thank you', zh: '非常感谢', ja: 'ありがとう', ko: '고마워' }, 'cam on thank you tks thanks grateful', 'cam on,thanks,tks,thank you,ty,biet on', 22),
      s('sovi-daily', 'daily-sorry', 'sticker', 'daily', { vi: 'Xin lỗi nha', en: 'So sorry', zh: '不好意思', ja: 'ごめんね', ko: '미안해' }, 'xin loi sorry sr my bad apologize', 'xin loi,sorry,sr,loi minh,minh sai', 23),
      s('sovi-daily', 'daily-goodnight', 'sticker', 'daily', { vi: 'Chúc ngủ ngon', en: 'Good night', zh: '晚安啦', ja: 'おやすみ', ko: '잘 자요' }, 'chuc ngu ngon goodnight g9 sleep moon', 'ngu ngon,goodnight,good night,g9,gn,chuc ngu ngon', 24),
    ],
  },
]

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

export function resolvePackName(pack: StickerPack, locale: string): string {
  const short = locale.split('-')[0] || 'vi'
  return pack.name[short] || pack.name.vi || pack.name.en || pack.slug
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

export function normalizeStickerQuery(value: string): string {
  return value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/đ/g, 'd')
    .replace(/[^a-z0-9/]+/g, ' ')
    .trim()
}

export function matchCatalogSticker(sticker: CatalogSticker, query: string): boolean {
  const needle = normalizeStickerQuery(query)
  if (!needle) return true
  const haystack = [sticker.slug, sticker.keywords, sticker.suggestPhrases ?? '', ...Object.values(sticker.labels)].join(' ')
  return normalizeStickerQuery(haystack).includes(needle)
}

export function suggestCatalogStickers(
  packs: StickerPack[],
  rawText: string,
  favoriteSlugs: ReadonlySet<string> = new Set(),
  limit = 6,
): CatalogSticker[] {
  const normQ = normalizeStickerQuery(rawText)
  if (!normQ || normQ.length < 2 || rawText.trim().startsWith('/') || limit <= 0) return []
  const paddedQ = ` ${normQ} `
  const tokens = normQ.split(' ').filter(t => t.length >= 2)
  const scored: Array<{ item: CatalogSticker; score: number }> = []
  for (const pack of packs) {
    for (const item of pack.stickers) {
      let score = 0
      if (item.suggestPhrases) {
        for (const rawPhrase of item.suggestPhrases.split(',')) {
          const p = normalizeStickerQuery(rawPhrase)
          if (!p) continue
          if (p === normQ) score += 100
          else if (paddedQ.includes(` ${p} `)) score += 70 + p.split(' ').length * 10
          else if (p.startsWith(normQ)) score += 40
        }
      }
      const kwNorm = ` ${normalizeStickerQuery(item.keywords)} `
      for (const tok of tokens) {
        if (kwNorm.includes(` ${tok} `)) score += 20
      }
      for (const label of Object.values(item.labels)) {
        const nl = normalizeStickerQuery(label)
        if (nl === normQ) score += 80
        else if (nl.includes(normQ)) score += 25
      }
      if (score > 0) {
        if (item.favorite || favoriteSlugs.has(item.slug)) score += 15
        scored.push({ item, score })
      }
    }
  }
  scored.sort((a, b) => b.score - a.score)
  return scored.slice(0, limit).map(entry => entry.item)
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
