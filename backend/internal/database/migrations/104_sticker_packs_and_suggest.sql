ALTER TABLE stickers ADD COLUMN IF NOT EXISTS suggest_phrases TEXT NOT NULL DEFAULT '';

-- Backfill trigger phrases for original Sovi pack so suggestions feel natural in vi/en.
UPDATE stickers SET suggest_phrases = v.phrases
FROM (VALUES
    ('sovi-hi', 'chao,xin chao,hi,hello,helo,yo,hey'),
    ('sovi-love', 'thuong,yeu,love,tym,tim,iu,thich'),
    ('sovi-laugh', 'cuoi,haha,hihi,lol,lmao,xiu,buon cuoi'),
    ('sovi-ok', 'ok,oke,okay,on ap,duoc,nhat tri,chuan'),
    ('sovi-shock', 'ha,soc,wow,omg,bat ngo,troi oi,vai'),
    ('sovi-cry', 'buon,khoc,huhu,sad,cry,tui than'),
    ('sovi-sleepy', 'buon ngu,ngu,sleep,zzz,ngap,met'),
    ('sovi-angry', 'doi,gian,buc,angry,tuc,met moi'),
    ('sovi-coffee', 'ca phe,coffee,cafe,cf,phin,tinh ngu,sang'),
    ('sovi-translate', 'dich,translate,ai,phien dich,ngon ngu'),
    ('sovi-travel', 'du lich,travel,di choi,ho chieu,passport,bay'),
    ('sovi-party', 'chuc mung,party,confetti,vui qua,mung,snvv'),
    ('sovi-typing', 'dang go,nhan tin,rep,typing,cho ti'),
    ('sovi-clap', 'qua dinh,vo tay,clap,gioi qua,xuat sac,hay'),
    ('sovi-shy', 'ngai,xau ho,shy,do mat,khen'),
    ('sovi-cheers', 'can ly,tra sua,boba,cheers,uong,dzô'),
    ('meme-this-is-fine', 'van on,on ma,khong sao,this is fine,chay'),
    ('meme-brain-lag', 'nao lag,lag,loading,do may,khong hieu,lu'),
    ('meme-dramatic-zoom', 'nghi ngo,sus,dang ngo,soi,check var'),
    ('meme-mind-blown', 'giac ngo,ngo ra,hieu roi,chan ly,mind blown'),
    ('meme-waiting-forever', 'doi,cho,seen,khong rep,mon moi,waiting'),
    ('meme-take-my-money', 'chot don,mua,tien,sale,shopping,order'),
    ('meme-no-more-work', 'het cuu,bo cuoc,tan chay,met qua,chiu'),
    ('meme-flex-rich', 'flex,ngau,chill,khong lo,cool,deal')
) AS v(slug, phrases)
WHERE stickers.slug = v.slug;

INSERT INTO sticker_packs (slug, name_json, cover_url, is_official, is_active, sort_order)
VALUES
    ('sovi-work', '{"vi":"Đi làm & Deadline","en":"Work & Deadlines","zh":"职场与赶工","ja":"お仕事・締切","ko":"직장 & 마감"}'::jsonb, '/stickers/sovi/clean/work-yes-boss.webp', TRUE, TRUE, 20),
    ('sovi-slang', '{"vi":"Trend TikTok","en":"TikTok Trends","zh":"热梗潮流","ja":"トレンド反応","ko":"트렌드 반응"}'::jsonb, '/stickers/sovi/clean/slang-alo.webp', TRUE, TRUE, 30),
    ('sovi-love', '{"vi":"Đôi lứa & Cưng","en":"Sweet & Love","zh":"甜蜜恋爱","ja":"ラブ・きゅん","ko":"달콤한 사랑"}'::jsonb, '/stickers/sovi/clean/love-kiss.webp', TRUE, TRUE, 40),
    ('sovi-daily', '{"vi":"Hằng ngày","en":"Everyday Chat","zh":"日常问候","ja":"毎日スタンプ","ko":"일상 인사"}'::jsonb, '/stickers/sovi/clean/daily-hungry.webp', TRUE, TRUE, 50)
ON CONFLICT (slug) DO UPDATE SET
    name_json = EXCLUDED.name_json,
    cover_url = EXCLUDED.cover_url,
    is_official = EXCLUDED.is_official,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

INSERT INTO stickers (pack_id, slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, suggest_phrases, width, height, is_active, sort_order)
SELECT
    p.id, v.slug, v.kind, v.group_key, v.image_url, v.meme_vi_url,
    v.labels_json::jsonb, v.keywords, v.suggest_phrases, 384, 384, TRUE, v.sort_order
FROM (VALUES
    ('sovi-work', 'work-yes-boss', 'sticker', 'office', '/stickers/sovi/clean/work-yes-boss.webp', '/stickers/sovi/meme-vi/work-yes-boss.webp', '{"vi":"Dạ sếp!","en":"Yes boss!","zh":"收到老板","ja":"了解です！","ko":"네 알겠습니다"}', 'da sep em nhan roger boss ok clipboard', 'da sep,sep,em nhan,ro roi,yes boss,nhan viec,da a', 1),
    ('sovi-work', 'work-deadline', 'sticker', 'office', '/stickers/sovi/clean/work-deadline.webp', '/stickers/sovi/meme-vi/work-deadline.webp', '{"vi":"Chạy deadline","en":"Deadline rush","zh":"赶截止期","ja":"締切ダッシュ","ko":"마감 돌진"}', 'chay deadline laptop gap work rush', 'deadline,gap,chay deadline,lam viec,task,urgent', 2),
    ('sovi-work', 'work-lunch', 'sticker', 'office', '/stickers/sovi/clean/work-lunch.webp', NULL, '{"vi":"Cơm trưa nào","en":"Lunch time","zh":"吃午饭啦","ja":"ランチだー","ko":"점심 먹자"}', 'com trua an com lunch rice chopsticks', 'com trua,an trua,an com,lunch,nghi trua', 3),
    ('sovi-work', 'work-clock-out', 'sticker', 'office', '/stickers/sovi/clean/work-clock-out.webp', '/stickers/sovi/meme-vi/work-clock-out.webp', '{"vi":"Tan làm thôi!","en":"Clocking out!","zh":"下班啦！","ja":"退勤！","ko":"퇴근!"}', 'tan lam ve thoi di ve clock out sunset', 'tan lam,tan ca,ve thoi,di ve,clock out,ve nha', 4),
    ('sovi-work', 'work-ot-night', 'sticker', 'office', '/stickers/sovi/clean/work-ot-night.webp', NULL, '{"vi":"OT xuyên đêm","en":"Late-night OT","zh":"熬夜加班","ja":"深夜残業","ko":"야근 중"}', 'ot tang ca thuc khuya overtime night coffee', 'ot,tang ca,thuc khuya,xuyen dem,overtime,lam dem', 5),
    ('sovi-work', 'work-meeting', 'sticker', 'office', '/stickers/sovi/clean/work-meeting.webp', NULL, '{"vi":"Họp nữa hả?","en":"Another meeting?","zh":"又要开会？","ja":"また会議？","ko":"또 회의야?"}', 'hop meeting lich calendar alarm clock', 'hop,meeting,hop nua,lich hop,alarm', 6),
    ('sovi-work', 'work-payday', 'sticker', 'office', '/stickers/sovi/clean/work-payday.webp', '/stickers/sovi/meme-vi/work-payday.webp', '{"vi":"Lương về rồi!","en":"Payday!","zh":"发工资啦！","ja":"給料日！","ko":"월급날!"}', 'luong ve ting ting payday coins salary money', 'luong,luong ve,ting ting,payday,co tien,thuong', 7),
    ('sovi-work', 'work-kpi-down', 'sticker', 'office', '/stickers/sovi/clean/work-kpi-down.webp', NULL, '{"vi":"Xỉu vì KPI","en":"KPI knockout","zh":"KPI 崩溃","ja":"KPIで気絶","ko":"KPI 멘붕"}', 'kpi xiu down chart dizzy exhausted work', 'kpi,ap luc,doanh so,xuong,xiu,bao cao', 8),

    ('sovi-slang', 'slang-alo', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-alo.webp', '/stickers/sovi/meme-vi/slang-alo.webp', '{"vi":"Ủa alo?","en":"Wait what?","zh":"啥情况？","ja":"え、なに？","ko":"어라 뭐지?"}', 'ua alo gi vay what phone question', 'ua alo,alo,ua,gi vay,chuyen gi,wait what,la sao', 9),
    ('sovi-slang', 'slang-slay', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-slay.webp', '/stickers/sovi/meme-vi/slang-slay.webp', '{"vi":"Đỉnh nóc!","en":"Total slay","zh":"太绝了！","ja":"神ってる！","ko":"완전 최고!"}', 'dinh noc slay crown queen king tiktok trend', 'dinh noc,slay,kich tran,qua dinh,xinh qua,dep qua,peak', 10),
    ('sovi-slang', 'slang-cringe', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-cringe.webp', NULL, '{"vi":"Rợn da gà","en":"Big cringe","zh":"尴尬了","ja":"うわぁ…","ko":"오글거려"}', 'cringe ron da ga ngai giong awkward', 'cringe,ron,so qua,que,ngai gium,ky cuc', 11),
    ('sovi-slang', 'slang-sip-tea', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-sip-tea.webp', '/stickers/sovi/meme-vi/slang-sip-tea.webp', '{"vi":"Hóng biến","en":"Sipping tea","zh":"吃瓜看戏","ja":"お茶して見学","ko":"팝콘각"}', 'hong bien uong tra drama tea gossip', 'hong,hong bien,drama,uong tra,ke nghe,co bien,tea', 12),
    ('sovi-slang', 'slang-facepalm', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-facepalm.webp', NULL, '{"vi":"Bó tay luôn","en":"Facepalm","zh":"无语了","ja":"お手上げ","ko":"할 말이 없다"}', 'bo tay facepalm chiu thua thua roi', 'bo tay,can loi,chiu,facepalm,thua', 13),
    ('sovi-slang', 'slang-tease', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-tease.webp', NULL, '{"vi":"Cà khịa","en":"Cheeky wink","zh":"调皮一下","ja":"ニヤリ","ko":"장난기"}', 'ca khia wink cheeky tease smirk playful', 'ca khia,khia,troll,gheu,dua thoi,hehe', 14),
    ('sovi-slang', 'slang-rofl', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-rofl.webp', NULL, '{"vi":"Cười lăn lộn","en":"ROFL","zh":"笑到打滚","ja":"腹筋崩壊","ko":"데굴데굴"}', 'cuoi lan lon rofl haha belly laugh stars', 'cuoi lan,rofl,hahaha,dau bung,mac cuoi,hai qua', 15),
    ('sovi-slang', 'slang-ten-points', 'sticker', 'tiktok', '/stickers/sovi/clean/slang-ten-points.webp', '/stickers/sovi/meme-vi/slang-ten-points.webp', '{"vi":"10 điểm!","en":"10/10 stars","zh":"满分！","ja":"10点満点！","ko":"10점 만점!"}', '10 diem tuyet voi star medal perfect', '10 diem,muoi diem,10/10,khong co nhung,tuyet voi,perfect', 16),

    ('sovi-love', 'love-miss-you', 'sticker', 'love', '/stickers/sovi/clean/love-miss-you.webp', NULL, '{"vi":"Nhớ quá đi","en":"Miss you","zh":"好想你","ja":"会いたいな","ko":"보고 싶어"}', 'nho qua miss you cloud heart dream', 'nho,nho qua,nho em,nho anh,miss you,miss u', 17),
    ('sovi-love', 'love-kiss', 'sticker', 'love', '/stickers/sovi/clean/love-kiss.webp', NULL, '{"vi":"Hôn gió nè","en":"Blowing kiss","zh":"飞吻给你","ja":"投げキッス","ko":"손키스"}', 'hon gio kiss chụt love heart moah', 'hon,hun,kiss,moah,chut,yeu qua', 18),
    ('sovi-love', 'love-hug', 'sticker', 'love', '/stickers/sovi/clean/love-hug.webp', NULL, '{"vi":"Ôm cái nào","en":"Big hug","zh":"抱抱你","ja":"ぎゅっ","ko":"안아줘"}', 'om cai hug arms open warm cozy', 'om,om cai,hug,an ui,thuong nha', 19),
    ('sovi-love', 'love-flower', 'sticker', 'love', '/stickers/sovi/clean/love-flower.webp', NULL, '{"vi":"Làm lành nha","en":"Peace flowers","zh":"和好吧","ja":"仲直りしよう","ko":"화해하자"}', 'lam lanh hoa bouquet flower sorry cute', 'lam lanh,tang hoa,hoa ne,het gian,sorry babe', 20),

    ('sovi-daily', 'daily-hungry', 'sticker', 'daily', '/stickers/sovi/clean/daily-hungry.webp', NULL, '{"vi":"Đói bụng quá","en":"So hungry","zh":"好饿啊","ja":"お腹すいた","ko":"배고파"}', 'doi bung an gi mi pho noodle hungry', 'doi,doi bung,an gi,them an,mi,pho,bun,hungry', 21),
    ('sovi-daily', 'daily-thanks', 'sticker', 'daily', '/stickers/sovi/clean/daily-thanks.webp', NULL, '{"vi":"Cảm ơn nhiều","en":"Thank you","zh":"非常感谢","ja":"ありがとう","ko":"고마워"}', 'cam on thank you tks thanks grateful', 'cam on,thanks,tks,thank you,ty,biet on', 22),
    ('sovi-daily', 'daily-sorry', 'sticker', 'daily', '/stickers/sovi/clean/daily-sorry.webp', NULL, '{"vi":"Xin lỗi nha","en":"So sorry","zh":"不好意思","ja":"ごめんね","ko":"미안해"}', 'xin loi sorry sr my bad apologize', 'xin loi,sorry,sr,loi minh,minh sai', 23),
    ('sovi-daily', 'daily-goodnight', 'sticker', 'daily', '/stickers/sovi/clean/daily-goodnight.webp', NULL, '{"vi":"Chúc ngủ ngon","en":"Good night","zh":"晚安啦","ja":"おやすみ","ko":"잘 자요"}', 'chuc ngu ngon goodnight g9 sleep moon', 'ngu ngon,goodnight,good night,g9,gn,chuc ngu ngon', 24)
) AS v(pack_slug, slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, suggest_phrases, sort_order)
JOIN sticker_packs p ON p.slug = v.pack_slug
ON CONFLICT (slug) DO UPDATE SET
    pack_id = EXCLUDED.pack_id,
    kind = EXCLUDED.kind,
    group_key = EXCLUDED.group_key,
    image_url = EXCLUDED.image_url,
    meme_vi_url = EXCLUDED.meme_vi_url,
    labels_json = EXCLUDED.labels_json,
    keywords = EXCLUDED.keywords,
    suggest_phrases = EXCLUDED.suggest_phrases,
    width = EXCLUDED.width,
    height = EXCLUDED.height,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order;
