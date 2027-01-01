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
  {
    slug: 'real-cats',
    name: { vi: 'Meme Mèo Thực', en: 'Real Cat Memes', zh: '真猫表情包', ja: 'リアル猫ミーム', ko: '리얼 고양이 밈' },
    coverUrl: '/stickers/cats/meme-vi/cat-01-curious.webp',
    isOfficial: true,
    sortOrder: 60,
    stickers: [
      { slug: 'cat-01-curious', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-01-curious.webp', memeViUrl: '/stickers/cats/meme-vi/cat-01-curious.webp', labels: { vi: 'Hả? Gì cơ?', en: 'Curious tilt', zh: '嗯？什么？', ja: 'ん？なあに？', ko: '응? 뭐라고?' }, keywords: 'meo hoi cham hoi ha gi co curious tilt question', suggestPhrases: 'meo hoi,ha gi co,gi co,cham hoi,meo ngac nhien', width: 384, height: 384, sortOrder: 1 },
      { slug: 'cat-02-shock', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-02-shock.webp', memeViUrl: '/stickers/cats/meme-vi/cat-02-shock.webp', labels: { vi: 'Sốc tận nóc', en: 'Shocked', zh: '震惊', ja: 'びっくり！', ko: '깜짝!' }, keywords: 'meo soc bang hoang shock omg surprised lightning', suggestPhrases: 'meo soc,soc tan noc,bang hoang,gi vay troi,omg', width: 384, height: 384, sortOrder: 2 },
      { slug: 'cat-03-side-eye', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-03-side-eye.webp', memeViUrl: '/stickers/cats/meme-vi/cat-03-side-eye.webp', labels: { vi: 'Liếc xéo', en: 'Side-eye', zh: '斜眼看', ja: 'ジト目', ko: '눈치' }, keywords: 'meo liec xeo hmm side eye nghi ngo', suggestPhrases: 'liec xeo,meo liec,hmm,de xem,nghi qua', width: 384, height: 384, sortOrder: 3 },
      { slug: 'cat-04-blank', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-04-blank.webp', memeViUrl: '/stickers/cats/meme-vi/cat-04-blank.webp', labels: { vi: 'Não trống rỗng', en: 'Blank stare', zh: '放空呆滞', ja: '真顔', ko: '멍때림' }, keywords: 'meo nao trong rong blank disconnected loading ngo', suggestPhrases: 'nao trong rong,mat ket noi,disconnected,meo ngo,mat hon,trang tinh', width: 384, height: 384, sortOrder: 4 },
      { slug: 'cat-05-smirk', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-05-smirk.webp', memeViUrl: '/stickers/cats/meme-vi/cat-05-smirk.webp', labels: { vi: 'Cười nhếch mép', en: 'Cheeky smirk', zh: '坏笑', ja: 'ニヤリ', ko: '씨익' }, keywords: 'meo nhech mep cool kinh ram smirk sunglasses', suggestPhrases: 'meo ngau,kinh ram,nhech mep,meo cool,oach', width: 384, height: 384, sortOrder: 5 },
      { slug: 'cat-06-laugh', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-06-laugh.webp', memeViUrl: '/stickers/cats/meme-vi/cat-06-laugh.webp', labels: { vi: 'Cười tít mắt', en: 'Happy laugh', zh: '眯眼笑', ja: '満面の笑み', ko: '빵긋' }, keywords: 'meo cuoi tit mat haha laugh tear vui', suggestPhrases: 'meo cuoi,cuoi ra nuoc mat,ha ha,cuoi tit mat', width: 384, height: 384, sortOrder: 6 },
      { slug: 'cat-07-blep', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-07-blep.webp', memeViUrl: '/stickers/cats/meme-vi/cat-07-blep.webp', labels: { vi: 'Lè lưỡi ngố', en: 'Tiny blep', zh: '吐舌卖萌', ja: 'てへぺろ', ko: '메롱' }, keywords: 'meo le luoi ngo hi hi blep cute blossom blush', suggestPhrases: 'meo le luoi,hi hi,le luoi,ngo nghech,blep', width: 384, height: 384, sortOrder: 7 },
      { slug: 'cat-08-judging', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-08-judging.webp', memeViUrl: '/stickers/cats/meme-vi/cat-08-judging.webp', labels: { vi: 'Nheo mắt phán xét', en: 'Squint judge', zh: '眯眼审视', ja: 'じっと見る', ko: '의심 눈초리' }, keywords: 'meo nheo mat phan xet sus mustache judge', suggestPhrases: 'phan xet,nheo mat,meo phan xet,sus,kha nghi', width: 384, height: 384, sortOrder: 8 },
      { slug: 'cat-09-sad-eyes', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-09-sad-eyes.webp', memeViUrl: '/stickers/cats/meme-vi/cat-09-sad-eyes.webp', labels: { vi: 'Mắt rưng rưng', en: 'Sad pleading', zh: '委屈巴巴', ja: 'うるうる', ko: '글썽글썽' }, keywords: 'meo mat rung rung buon khoc sad pleading shy', suggestPhrases: 'rung rung,meo buon,toi nghiep,tui than,pleading', width: 384, height: 384, sortOrder: 9 },
      { slug: 'cat-10-pout', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-10-pout.webp', memeViUrl: '/stickers/cats/meme-vi/cat-10-pout.webp', labels: { vi: 'Dỗi nặng', en: 'Grumpy pout', zh: '不开心', ja: 'むすっ', ko: '뾰루퉁' }, keywords: 'meo doi nang rain cloud pout grumpy', suggestPhrases: 'doi nang,meo doi,kho chiu,rain cloud,gian doi', width: 384, height: 384, sortOrder: 10 },
      { slug: 'cat-11-panic', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-11-panic.webp', memeViUrl: '/stickers/cats/meme-vi/cat-11-panic.webp', labels: { vi: 'Ôm đầu hoảng hốt', en: 'Paws on head', zh: '抱头崩溃', ja: '頭を抱える', ko: '멘붕' }, keywords: 'meo om dau hoang hot panic stress sweat', suggestPhrases: 'hoang hot,om dau,meo hoang,toang roi,stress,vo dau', width: 384, height: 384, sortOrder: 11 },
      { slug: 'cat-12-tired', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-12-tired.webp', memeViUrl: '/stickers/cats/meme-vi/cat-12-tired.webp', labels: { vi: 'Bẹp dí hết pin', en: 'Exhausted flat', zh: '累瘫了', ja: 'ぐったり', ko: '지침' }, keywords: 'meo bep di het pin 0% tired flat exhausted', suggestPhrases: 'het pin,0%,bep di,can pin,kiet suc,meo met', width: 384, height: 384, sortOrder: 12 },
      { slug: 'cat-13-grumpy', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-13-grumpy.webp', memeViUrl: '/stickers/cats/meme-vi/cat-13-grumpy.webp', labels: { vi: 'Mặt quạu', en: 'Grumpy ears', zh: '炸毛生气', ja: 'イライラ', ko: '심기 불편' }, keywords: 'meo mat quau tuc a grumpy angry ears', suggestPhrases: 'mat quau,tuc a,meo quau,meo gian,cau co,buc minh', width: 384, height: 384, sortOrder: 13 },
      { slug: 'cat-14-scream', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-14-scream.webp', memeViUrl: '/stickers/cats/meme-vi/cat-14-scream.webp', labels: { vi: 'Gào hết cỡ', en: 'Dramatic meow', zh: '大声尖叫', ja: '絶叫', ko: '절규' }, keywords: 'meo gao het co aaaaa scream dramatic meow', suggestPhrases: 'gao het co,aaaaa,la het,cuu voi,meo gao', width: 384, height: 384, sortOrder: 14 },
      { slug: 'cat-15-wave', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-15-wave.webp', memeViUrl: '/stickers/cats/meme-vi/cat-15-wave.webp', labels: { vi: 'Giơ tay xin chào', en: 'Raised paw', zh: '举爪打招呼', ja: 'はーい', ko: '손!' }, keywords: 'meo gio tay xin chao hi wave paw hello', suggestPhrases: 'meo chao,gio tay,hi ne,chao ca nha,xin chao', width: 384, height: 384, sortOrder: 15 },
      { slug: 'cat-16-glare', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-16-glare.webp', memeViUrl: '/stickers/cats/meme-vi/cat-16-glare.webp', labels: { vi: 'Nhìn đầy sát khí', en: 'Intense glare', zh: '死亡凝视', ja: '睨み', ko: '노려보기' }, keywords: 'meo nhin day sat khi gi do glare angry stare', suggestPhrases: 'sat khi,gi do,nhin gi,cay cu,liec gian', width: 384, height: 384, sortOrder: 16 },
      { slug: 'cat-17-polite', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-17-polite.webp', memeViUrl: '/stickers/cats/meme-vi/cat-17-polite.webp', labels: { vi: 'Cười lịch sự', en: 'Polite smile', zh: '礼貌微笑', ja: 'おすまし笑顔', ko: '예의 바른 미소' }, keywords: 'meo cuoi lich su halo polite smile cute', suggestPhrases: 'lich su,cuoi guong,meo ngoan,hien lanh,thien than', width: 384, height: 384, sortOrder: 17 },
      { slug: 'cat-18-beg', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-18-beg.webp', memeViUrl: '/stickers/cats/meme-vi/cat-18-beg.webp', labels: { vi: 'Chắp tay năn nỉ', en: 'Begging please', zh: '双手合十求求', ja: 'お願い', ko: '제발' }, keywords: 'meo chap tay nan ni please beg kitten', suggestPhrases: 'nan ni,lam on,xin day,meo nan ni,please', width: 384, height: 384, sortOrder: 18 },
      { slug: 'cat-19-bliss', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-19-bliss.webp', memeViUrl: '/stickers/cats/meme-vi/cat-19-bliss.webp', labels: { vi: 'Phê pha mãn nguyện', en: 'Pure bliss', zh: '一脸享受', ja: 'うっとり', ko: '황홀' }, keywords: 'meo phe pha man nguyen bliss heart pray', suggestPhrases: 'phe pha,man nguyen,suong qua,da qua,bliss', width: 384, height: 384, sortOrder: 19 },
      { slug: 'cat-20-peek', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-20-peek.webp', memeViUrl: '/stickers/cats/meme-vi/cat-20-peek.webp', labels: { vi: 'Ló mặt hóng', en: 'Sneaky peek', zh: '探头偷看', ja: 'ちらっ', ko: '빼꼼' }, keywords: 'meo lo mat hong sneak peek black cat', suggestPhrases: 'lo mat,hong chuyen,meo hong,ngo nghieng,peek', width: 384, height: 384, sortOrder: 20 },
      { slug: 'cat-21-yawn', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-21-yawn.webp', memeViUrl: '/stickers/cats/meme-vi/cat-21-yawn.webp', labels: { vi: 'Ngáp rách miệng', en: 'Huge yawn', zh: '打大哈欠', ja: '大あくび', ko: '하품' }, keywords: 'meo ngap rach mieng huge yawn zzz tired', suggestPhrases: 'ngap,ngap ngu,meo ngap,chan qua,buon ngu qua', width: 384, height: 384, sortOrder: 21 },
      { slug: 'cat-22-sleepy', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-22-sleepy.webp', memeViUrl: '/stickers/cats/meme-vi/cat-22-sleepy.webp', labels: { vi: 'Díp mắt buồn ngủ', en: 'Drowsy sleepy', zh: '困得睁不开', ja: 'ねむい', ko: '꾸벅꾸벅' }, keywords: 'meo dip mat buon ngu drowsy sleepy moon zz', suggestPhrases: 'dip mat,ngu gat,di ngu,meo ngu,ngu day', width: 384, height: 384, sortOrder: 22 },
      { slug: 'cat-23-loaf', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-23-loaf.webp', memeViUrl: '/stickers/cats/meme-vi/cat-23-loaf.webp', labels: { vi: 'Ổ bánh mì bình thản', en: 'Calm loaf', zh: '镇定揣手手', ja: '香箱座り', ko: '식빵 굽기' }, keywords: 'meo o banh mi binh than loaf calm bread', suggestPhrases: 'banh mi,o banh mi,binh than,ngoi yen,loaf', width: 384, height: 384, sortOrder: 23 },
      { slug: 'cat-24-bedhead', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-24-bedhead.webp', memeViUrl: '/stickers/cats/meme-vi/cat-24-bedhead.webp', labels: { vi: 'Mới ngủ dậy', en: 'Messy bedhead', zh: '刚睡醒懵圈', ja: '寝起き', ko: '자다 깸' }, keywords: 'meo moi ngu day 5% alarm messy bedhead', suggestPhrases: 'moi ngu day,5%,dau bu,bao thuc,thuc day,sang som', width: 384, height: 384, sortOrder: 24 },
      { slug: 'cat-25-shout', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-25-shout.webp', memeViUrl: '/stickers/cats/meme-vi/cat-25-shout.webp', labels: { vi: 'Kêu gào trời ơi', en: 'Shouting meow', zh: '仰天长啸', ja: 'にゃー！', ko: '야옹!' }, keywords: 'meo keu gao troi oi meomeo shout meow', suggestPhrases: 'meomeo,keu gao,meo keu,troi oi la troi,meow', width: 384, height: 384, sortOrder: 25 },
      { slug: 'cat-26-stretch', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-26-stretch.webp', memeViUrl: '/stickers/cats/meme-vi/cat-26-stretch.webp', labels: { vi: 'Vươn vai sảng khoái', en: 'Big stretch', zh: '伸懒腰', ja: 'のびー', ko: '기지개' }, keywords: 'meo vuon vai sang khoai duoi stretch yoga', suggestPhrases: 'vuon vai,duoi,sang khoai,giai lao,stretch', width: 384, height: 384, sortOrder: 26 },
      { slug: 'cat-27-sniff', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-27-sniff.webp', memeViUrl: '/stickers/cats/meme-vi/cat-27-sniff.webp', labels: { vi: 'Dí sát mũi soi', en: 'Close-up sniff', zh: '凑近闻闻', ja: 'くんくん', ko: '킁킁' }, keywords: 'meo di sat mui soi crosshair sniff zoom', suggestPhrases: 'di sat,soi ky,meo soi,ngui,sniff,zoom', width: 384, height: 384, sortOrder: 27 },
      { slug: 'cat-28-turnback', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-28-turnback.webp', memeViUrl: '/stickers/cats/meme-vi/cat-28-turnback.webp', labels: { vi: 'Ngoảnh lại hết hồn', en: 'Startled turn', zh: '回头吓一跳', ja: '振り返り驚き', ko: '화들짝' }, keywords: 'meo ngoanh lai het hon ha startled turn', suggestPhrases: 'het hon,ngoanh lai,giat minh,ha?!,bat thinh linh', width: 384, height: 384, sortOrder: 28 },
      { slug: 'cat-29-sweet', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-29-sweet.webp', memeViUrl: '/stickers/cats/meme-vi/cat-29-sweet.webp', labels: { vi: 'Ngọt lịm tim', en: 'Sweet smile', zh: '甜甜微笑', ja: 'にっこり', ko: '방긋 미소' }, keywords: 'meo ngot lim tim hoa hong rose hearts sweet', suggestPhrases: 'ngot lim,tang hoa hong,de thuong,iu qua,sweet', width: 384, height: 384, sortOrder: 29 },
      { slug: 'cat-30-fold', packSlug: 'real-cats', kind: 'meme', group: 'cats', imageUrl: '/stickers/cats/clean/cat-30-fold.webp', memeViUrl: '/stickers/cats/meme-vi/cat-30-fold.webp', labels: { vi: 'Ngơ ngác tai cụp', en: 'Puzzled fold', zh: '懵懵折耳', ja: 'きょとん', ko: '어리둥절' }, keywords: 'meo ngo ngac tai cup fold puzzled question', suggestPhrases: 'ngo ngac,tai cup,khong hieu gi,bo ngo,fold', width: 384, height: 384, sortOrder: 30 },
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
    .replace(/[^\p{L}\p{N}/]+/gu, ' ')
    .trim()
}

function matchesStickerNeedle(sticker: CatalogSticker, needle: string): boolean {
  const haystack = [sticker.slug, sticker.keywords, sticker.suggestPhrases ?? '', ...Object.values(sticker.labels)].join(' ')
  return normalizeStickerQuery(haystack).includes(needle)
}

// Short and ambiguous words do not identify a sticker on their own.
const ambiguousStickerWords = new Set([
  'ha', 'cho', 'doi', 'tim', 'bay', 'sang', 'ai', 'em', 'anh', 'ban', 'qua', 'roi', 'day',
  'the', 'is', 'to', 'an', 'me', 'no', 'on', 'do', 'lu', 'co', 'di', 'la', 'lo', 'ra', 've', 'nao', 'meo',
])
const stickerPhrases = new WeakMap<CatalogSticker, string[]>()

function suggestionPhrases(item: CatalogSticker): string[] {
  let phrases = stickerPhrases.get(item)
  if (!phrases) {
    phrases = [...(item.suggestPhrases ?? '').split(','), ...Object.values(item.labels)]
      .map(normalizeStickerQuery).filter(Boolean)
    stickerPhrases.set(item, phrases)
  }
  return phrases
}

function stickerPhraseMatches(query: string, phrase: string): boolean {
  if (!phrase || ambiguousStickerWords.has(phrase)) return false
  if (/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(phrase)) {
    return Array.from(phrase).length === 1 ? query === phrase : query.includes(phrase)
  }
  if (phrase.length < 3 && phrase !== 'hi' && phrase !== 'ok') return false
  return (' ' + query + ' ').includes(' ' + phrase + ' ')
}

export function matchCatalogSticker(sticker: CatalogSticker, query: string): boolean {
  const needle = normalizeStickerQuery(query)
  return !needle || matchesStickerNeedle(sticker, needle)
}

/** Normalize once for the whole current catalog, without retaining user query or catalog state. */
export function filterCatalogStickers(stickers: CatalogSticker[], query: string): CatalogSticker[] {
  const needle = normalizeStickerQuery(query)
  return needle ? stickers.filter(sticker => matchesStickerNeedle(sticker, needle)) : stickers.slice()
}

export function suggestCatalogStickers(
  packs: StickerPack[], rawText: string, favoriteSlugs: ReadonlySet<string> = new Set(), limit = 6,
): CatalogSticker[] {
  const query = normalizeStickerQuery(rawText)
  if (!query || rawText.trim().startsWith('/') || limit <= 0) return []
  const scored: Array<{ item: CatalogSticker; score: number }> = []
  for (const pack of packs) {
    for (const item of pack.stickers) {
      let score = 0
      for (const phrase of suggestionPhrases(item)) {
        if (stickerPhraseMatches(query, phrase)) score = Math.max(score, (phrase === query ? 100 : 50) + phrase.length)
      }
      if (score > 0) {
        if (item.favorite || favoriteSlugs.has(item.slug)) score++
        scored.push({ item, score })
      }
    }
  }
  scored.sort((a, b) => b.score - a.score)
  return scored.slice(0, limit).map(entry => entry.item)
}

export function bundledSticker(slug: string): CatalogSticker | undefined {
  for (const pack of defaultStickerPacks) {
    const item = pack.stickers.find(sticker => sticker.slug === slug)
    if (item) return item
  }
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
