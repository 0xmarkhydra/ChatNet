/// Copy for the leveled travel badges, keyed by the server badge code.
const travelBadgeMessages = <String, Map<String, String>>{
  'vi': {
    'travel.badgeBronze': 'Đồng',
    'travel.badgeSilver': 'Bạc',
    'travel.badgeGold': 'Vàng',
    'travel.badgePlatinum': 'Bạch kim',
    'travel.badgeDiamond': 'Kim cương',
    'travel.badgeCondition': 'Điều kiện',
    'travel.badgeMaxLevel': 'Đã đạt cấp cao nhất',
    'travel.badgeEvidence':
        'Chỉ tính nội dung công khai. Cấp có thể giảm khi bạn xóa hoặc ẩn nội dung.',
    'travel.badge_halong': 'Vịnh Rồng Hạ',
    'travel.badge_terrace': 'Nấc Thang Lên Mây',
    'travel.badge_lungcu': 'Cờ Bay Cực Bắc',
    'travel.badge_turtle': 'Truyền Thuyết Gươm Thần',
    'travel.badge_hue': 'Dấu Ấn Cố Đô',
    'travel.badge_hoian': 'Phố Đêm Hoa Đăng',
    'travel.badge_dragon': 'Rồng Lửa Sông Hàn',
    'travel.badge_cham': 'Bí Ẩn Tháp Chàm',
    'travel.badge_cave': 'Kỳ Quan Lòng Đất',
    'travel.badge_benthanh': 'Nhịp Sống Sài Thành',
    'travel.badge_market': 'Chợ Nổi Tinh Mơ',
    'travel.badge_pho': 'Hồn Phở Việt',
    'travel.badge_coffee': 'Giọt Phin Thong Thả',
    'travel.badge_nonla': 'Nón Lá Hương Sen',
    'travel.badge_drum': 'Âm Vang Đông Sơn',
    'travel.badge_banhmi': 'Bánh Mì Xuống Phố',
    'travel.badge_tet': 'Tết Sum Vầy',
    'travel.badge_train': 'Chuyến Tàu Thống Nhất',
    'travel.badge_pass': 'Đèo Mây Gió Lộng',
    'travel.badge_lighthouse': 'Hải Đăng Quê Hương',
    'travel.badge_peak': 'Đỉnh Trời Chinh Phục',
    'travel.badge_sunrise': 'Bình Minh Đầu Tiên',
    'travel.badge_camp': 'Đêm Lửa Trại',
    'travel.badge_asean': 'Sải Cánh Đông Nam Á',
    'travel.badge_silk': 'Con Đường Tơ Lụa',
    'travel.badge_europe': 'Trời Âu Cổ Kính',
    'travel.badge_story': 'Người Kể Chuyện',
    'travel.badge_moment': 'Thợ Săn Khoảnh Khắc',
    'travel.badge_friends': 'Hội Bạn Bốn Phương',
    'travel.badge_green': 'Dấu Chân Xanh',
    'travel.badgeRule_halong':
        'Check-in tại Vịnh Hạ Long. Mỗi ngày tính một lần.',
    'travel.badgeRule_terrace':
        'Check-in tại Mù Cang Chải, Sa Pa, Hoàng Su Phì, Y Tý và Pù Luông. Mỗi điểm tính một lần.',
    'travel.badgeRule_lungcu':
        'Check-in tại Cột cờ Lũng Cú. Mỗi ngày tính một lần.',
    'travel.badgeRule_turtle':
        'Check-in tại Hồ Hoàn Kiếm. Mỗi ngày tính một lần.',
    'travel.badgeRule_hue':
        'Check-in tại Hoàng thành Huế. Mỗi ngày tính một lần.',
    'travel.badgeRule_hoian':
        'Check-in tại Phố cổ Hội An. Mỗi ngày tính một lần.',
    'travel.badgeRule_dragon':
        'Check-in tại Cầu Rồng Đà Nẵng. Mỗi ngày tính một lần.',
    'travel.badgeRule_cham':
        'Check-in tại các tháp Chăm: Mỹ Sơn, Po Nagar, Po Klong Garai, Po Sah Inư, Tháp Nhạn, Dương Long, Bánh Ít và Tháp Đôi. Mỗi điểm tính một lần.',
    'travel.badgeRule_cave':
        'Check-in tại khu vực Phong Nha – Kẻ Bàng, gồm Sơn Đoòng. Mỗi ngày tính một lần.',
    'travel.badgeRule_benthanh':
        'Check-in tại Chợ Bến Thành. Mỗi ngày tính một lần.',
    'travel.badgeRule_market':
        'Check-in tại chợ nổi Cái Răng, Phong Điền, Ngã Năm hoặc Cái Bè. Mỗi ngày tính một lần.',
    'travel.badgeRule_pho':
        'Viết check-in có nhắc đến phở. Mỗi ngày tính một lần.',
    'travel.badgeRule_coffee':
        'Viết check-in có nhắc đến cà phê. Mỗi ngày tính một lần.',
    'travel.badgeRule_nonla':
        'Check-in tại Làng Chuông, Hồ Tây, Kim Liên, Hồ Tịnh Tâm và Tràm Chim. Mỗi điểm tính một lần.',
    'travel.badgeRule_drum':
        'Check-in tại Bảo tàng Lịch sử Quốc gia, Đền Hùng, Cổ Loa, Ngọc Lũ và Đông Sơn. Mỗi điểm tính một lần.',
    'travel.badgeRule_banhmi':
        'Viết check-in có nhắc đến bánh mì. Mỗi ngày tính một lần.',
    'travel.badgeRule_tet':
        'Check-in ở Việt Nam từ 3 ngày trước đến 6 ngày sau mùng 1 Tết. Mỗi ngày tính một lần.',
    'travel.badgeRule_train':
        'Check-in ở 15 tỉnh thành có đường sắt Bắc Nam đi qua. Mỗi tỉnh thành tính một lần.',
    'travel.badgeRule_pass':
        'Check-in tại đèo Hải Vân, Ô Quy Hồ, Mã Pí Lèng, Khau Phạ, Pha Đin, Đèo Cả và Đèo Ngang. Mỗi điểm tính một lần.',
    'travel.badgeRule_lighthouse':
        'Check-in tại Phú Quốc, Côn Đảo, Lý Sơn, Cát Bà, Cô Tô, Phú Quý, Nam Du và Cù Lao Chàm. Mỗi điểm tính một lần.',
    'travel.badgeRule_peak':
        'Check-in tại Fansipan, Bà Đen, Tà Xùa, Ky Quan San, Lang Biang, Chứa Chan, Pu Ta Leng, Ngọc Linh và Tây Côn Lĩnh. Mỗi điểm tính một lần.',
    'travel.badgeRule_sunrise':
        'Check-in từ 4:30 đến 6:30 sáng (giờ Việt Nam) ở tỉnh thành ven biển Việt Nam. Mỗi ngày tính một lần.',
    'travel.badgeRule_camp':
        'Viết check-in có nhắc đến cắm trại hoặc lửa trại. Mỗi ngày tính một lần.',
    'travel.badgeRule_asean':
        'Check-in ở các nước Đông Nam Á ngoài Việt Nam. Mỗi nơi tính một lần.',
    'travel.badgeRule_silk':
        'Check-in ở các nước và vùng lãnh thổ châu Á ngoài Đông Nam Á. Mỗi nơi tính một lần.',
    'travel.badgeRule_europe':
        'Check-in ở các nước châu Âu. Mỗi nơi tính một lần.',
    'travel.badgeRule_story':
        'Viết check-in kèm bài kể từ 200 ký tự. Mỗi bài tính một lần.',
    'travel.badgeRule_moment': 'Check-in có kèm ảnh. Mỗi ngày tính một lần.',
    'travel.badgeRule_friends':
        'Đi cùng bạn đồng hành đã nhận lời mời trong chuyến đi được chia sẻ và đã bắt đầu. Mỗi người tính một lần.',
    'travel.badgeRule_green':
        'Check-in tại 12 vườn quốc gia, gồm Cúc Phương, Cát Tiên, Bạch Mã, Yok Đôn và Tràm Chim. Mỗi điểm tính một lần.',
  },
  'en': {
    'travel.badgeBronze': 'Bronze',
    'travel.badgeSilver': 'Silver',
    'travel.badgeGold': 'Gold',
    'travel.badgePlatinum': 'Platinum',
    'travel.badgeDiamond': 'Diamond',
    'travel.badgeCondition': 'How to earn it',
    'travel.badgeMaxLevel': 'Highest level reached',
    'travel.badgeEvidence':
        'Only public content counts. A level can drop when you delete or hide content.',
    'travel.badge_halong': 'Bay of the Descending Dragon',
    'travel.badge_terrace': 'Stairway to the Clouds',
    'travel.badge_lungcu': 'Flag of the Far North',
    'travel.badge_turtle': 'Legend of the Sacred Sword',
    'travel.badge_hue': 'Mark of the Old Capital',
    'travel.badge_hoian': 'Night of Lanterns',
    'travel.badge_dragon': 'Fire Dragon of the Han River',
    'travel.badge_cham': 'Mystery of the Cham Towers',
    'travel.badge_cave': 'Wonder Underground',
    'travel.badge_benthanh': 'Pulse of Saigon',
    'travel.badge_market': 'Floating Market at Dawn',
    'travel.badge_pho': 'Soul of Pho',
    'travel.badge_coffee': 'Slow Drip',
    'travel.badge_nonla': 'Conical Hat and Lotus',
    'travel.badge_drum': 'Echo of Dong Son',
    'travel.badge_banhmi': 'Banh Mi on the Street',
    'travel.badge_tet': 'Tet Together',
    'travel.badge_train': 'Reunification Express',
    'travel.badge_pass': 'Windswept Passes',
    'travel.badge_lighthouse': 'Lighthouse of Home',
    'travel.badge_peak': 'Conqueror of Peaks',
    'travel.badge_sunrise': 'First Light',
    'travel.badge_camp': 'Campfire Night',
    'travel.badge_asean': 'Wings over Southeast Asia',
    'travel.badge_silk': 'Silk Road',
    'travel.badge_europe': 'Old-World Europe',
    'travel.badge_story': 'Storyteller',
    'travel.badge_moment': 'Moment Hunter',
    'travel.badge_friends': 'Friends from Everywhere',
    'travel.badge_green': 'Green Footprint',
    'travel.badgeRule_halong': 'Check in at Ha Long Bay. Each day counts once.',
    'travel.badgeRule_terrace':
        'Check in at Mu Cang Chai, Sa Pa, Hoang Su Phi, Y Ty and Pu Luong. Each site counts once.',
    'travel.badgeRule_lungcu':
        'Check in at the Lung Cu Flag Tower. Each day counts once.',
    'travel.badgeRule_turtle':
        'Check in at Hoan Kiem Lake. Each day counts once.',
    'travel.badgeRule_hue':
        'Check in at the Hue Imperial City. Each day counts once.',
    'travel.badgeRule_hoian':
        'Check in at Hoi An Ancient Town. Each day counts once.',
    'travel.badgeRule_dragon':
        'Check in at the Dragon Bridge in Da Nang. Each day counts once.',
    'travel.badgeRule_cham':
        'Check in at Cham towers: My Son, Po Nagar, Po Klong Garai, Po Sah Inu, Thap Nhan, Duong Long, Banh It and Thap Doi. Each site counts once.',
    'travel.badgeRule_cave':
        'Check in at the Phong Nha – Ke Bang area, including Son Doong. Each day counts once.',
    'travel.badgeRule_benthanh':
        'Check in at Ben Thanh Market. Each day counts once.',
    'travel.badgeRule_market':
        'Check in at the Cai Rang, Phong Dien, Nga Nam or Cai Be floating market. Each day counts once.',
    'travel.badgeRule_pho':
        'Post a check-in that mentions pho. Each day counts once.',
    'travel.badgeRule_coffee':
        'Post a check-in that mentions coffee. Each day counts once.',
    'travel.badgeRule_nonla':
        'Check in at Chuong Village, West Lake, Kim Lien, Tinh Tam Lake and Tram Chim. Each site counts once.',
    'travel.badgeRule_drum':
        'Check in at the National Museum of History, Hung Temple, Co Loa, Ngoc Lu and Dong Son. Each site counts once.',
    'travel.badgeRule_banhmi':
        'Post a check-in that mentions banh mi. Each day counts once.',
    'travel.badgeRule_tet':
        "Check in within Vietnam from 3 days before to 6 days after Lunar New Year's Day. Each day counts once.",
    'travel.badgeRule_train':
        'Check in across the 15 provinces on the North–South railway. Each province counts once.',
    'travel.badgeRule_pass':
        'Check in at the Hai Van, O Quy Ho, Ma Pi Leng, Khau Pha, Pha Din, Ca and Ngang passes. Each site counts once.',
    'travel.badgeRule_lighthouse':
        'Check in at Phu Quoc, Con Dao, Ly Son, Cat Ba, Co To, Phu Quy, Nam Du and the Cham Islands. Each site counts once.',
    'travel.badgeRule_peak':
        'Check in at Fansipan, Ba Den, Ta Xua, Ky Quan San, Lang Biang, Chua Chan, Pu Ta Leng, Ngoc Linh and Tay Con Linh. Each site counts once.',
    'travel.badgeRule_sunrise':
        'Check in between 4:30 and 6:30 a.m. Vietnam time in a coastal province of Vietnam. Each day counts once.',
    'travel.badgeRule_camp':
        'Post a check-in that mentions camping or a campfire. Each day counts once.',
    'travel.badgeRule_asean':
        'Check in at Southeast Asian countries other than Vietnam. Each one counts once.',
    'travel.badgeRule_silk':
        'Check in at Asian countries and territories outside Southeast Asia. Each one counts once.',
    'travel.badgeRule_europe':
        'Check in at European countries. Each one counts once.',
    'travel.badgeRule_story':
        'Post a check-in with a story of at least 200 characters. Each post counts once.',
    'travel.badgeRule_moment': 'Check in with a photo. Each day counts once.',
    'travel.badgeRule_friends':
        'Travel with companions who accepted an invitation to a shared trip that has started. Each person counts once.',
    'travel.badgeRule_green':
        'Check in at 12 national parks, including Cuc Phuong, Cat Tien, Bach Ma, Yok Don and Tram Chim. Each site counts once.',
  },
  'zh': {
    'travel.badgeBronze': '青铜',
    'travel.badgeSilver': '白银',
    'travel.badgeGold': '黄金',
    'travel.badgePlatinum': '铂金',
    'travel.badgeDiamond': '钻石',
    'travel.badgeCondition': '获得条件',
    'travel.badgeMaxLevel': '已达最高等级',
    'travel.badgeEvidence': '仅计算公开内容。删除或隐藏内容后，等级可能下降。',
    'travel.badge_halong': '龙降之湾',
    'travel.badge_terrace': '云端天梯',
    'travel.badge_lungcu': '极北旗扬',
    'travel.badge_turtle': '神剑传说',
    'travel.badge_hue': '古都印记',
    'travel.badge_hoian': '灯火夜街',
    'travel.badge_dragon': '瀚江火龙',
    'travel.badge_cham': '占塔之谜',
    'travel.badge_cave': '地下奇观',
    'travel.badge_benthanh': '西贡脉动',
    'travel.badge_market': '晨曦水市',
    'travel.badge_pho': '越南粉之魂',
    'travel.badge_coffee': '悠然滴漏',
    'travel.badge_nonla': '斗笠莲香',
    'travel.badge_drum': '东山回响',
    'travel.badge_banhmi': '街头法包',
    'travel.badge_tet': '团圆春节',
    'travel.badge_train': '统一号列车',
    'travel.badge_pass': '云风山口',
    'travel.badge_lighthouse': '故乡灯塔',
    'travel.badge_peak': '登顶云天',
    'travel.badge_sunrise': '第一缕晨光',
    'travel.badge_camp': '篝火之夜',
    'travel.badge_asean': '翱翔东南亚',
    'travel.badge_silk': '丝绸之路',
    'travel.badge_europe': '古韵欧洲',
    'travel.badge_story': '旅途讲述者',
    'travel.badge_moment': '瞬间猎手',
    'travel.badge_friends': '四海之友',
    'travel.badge_green': '绿色足迹',
    'travel.badgeRule_halong': '在下龙湾签到。每天计一次。',
    'travel.badgeRule_terrace': '在木江界、沙坝、黄树皮、Y Ty 和 Pu Luong 签到。每个地点计一次。',
    'travel.badgeRule_lungcu': '在龙古旗台签到。每天计一次。',
    'travel.badgeRule_turtle': '在还剑湖签到。每天计一次。',
    'travel.badgeRule_hue': '在顺化皇城签到。每天计一次。',
    'travel.badgeRule_hoian': '在会安古镇签到。每天计一次。',
    'travel.badgeRule_dragon': '在岘港龙桥签到。每天计一次。',
    'travel.badgeRule_cham':
        '在占婆塔（美山、婆那加、Po Klong Garai、Po Sah Inu、Thap Nhan、Duong Long、Banh It、Thap Doi）签到。每个地点计一次。',
    'travel.badgeRule_cave': '在丰芽—格邦地区（含山洞窟）签到。每天计一次。',
    'travel.badgeRule_benthanh': '在滨城市场签到。每天计一次。',
    'travel.badgeRule_market': '在丐冷、丰田、Nga Nam 或丐北水上市场签到。每天计一次。',
    'travel.badgeRule_pho': '发布提到越南粉的签到。每天计一次。',
    'travel.badgeRule_coffee': '发布提到咖啡的签到。每天计一次。',
    'travel.badgeRule_nonla': '在Chuong 斗笠村、西湖、金莲、净心湖和 Tram Chim 签到。每个地点计一次。',
    'travel.badgeRule_drum': '在国家历史博物馆、雄王庙、古螺、玉缕和东山签到。每个地点计一次。',
    'travel.badgeRule_banhmi': '发布提到越南法包的签到。每天计一次。',
    'travel.badgeRule_tet': '从春节前3天到春节后6天，在越南签到。每天计一次。',
    'travel.badgeRule_train': '在南北铁路沿线的15个省市签到。每个省市计一次。',
    'travel.badgeRule_pass':
        '在海云、O Quy Ho、马丕冷、Khau Pha、Pha Din、Deo Ca 和横山等山口签到。每个地点计一次。',
    'travel.badgeRule_lighthouse':
        '在富国岛、昆岛、李山岛、吉婆岛、姑苏岛、富贵岛、南游群岛和占婆岛签到。每个地点计一次。',
    'travel.badgeRule_peak':
        '在番西邦峰、黑婆山、Ta Xua、Ky Quan San、浪平山、Chua Chan、Pu Ta Leng、玉灵山和西昆岭签到。每个地点计一次。',
    'travel.badgeRule_sunrise': '越南时间早上4:30至6:30，在越南沿海省市签到。每天计一次。',
    'travel.badgeRule_camp': '发布提到露营的签到。每天计一次。',
    'travel.badgeRule_asean': '在越南以外的东南亚国家签到。每个国家或地区计一次。',
    'travel.badgeRule_silk': '在东南亚以外的亚洲国家和地区签到。每个国家或地区计一次。',
    'travel.badgeRule_europe': '在欧洲国家签到。每个国家或地区计一次。',
    'travel.badgeRule_story': '发布附有至少200字符故事的签到。每篇计一次。',
    'travel.badgeRule_moment': '签到时附上照片。每天计一次。',
    'travel.badgeRule_friends': '与接受邀请的同伴一起，参加已分享且已开始的旅程。每人计一次。',
    'travel.badgeRule_green': '在12座国家公园签到，包括菊芳、吉仙、白马、约敦和 Tram Chim。每个地点计一次。',
  },
  'ja': {
    'travel.badgeBronze': 'ブロンズ',
    'travel.badgeSilver': 'シルバー',
    'travel.badgeGold': 'ゴールド',
    'travel.badgePlatinum': 'プラチナ',
    'travel.badgeDiamond': 'ダイヤモンド',
    'travel.badgeCondition': '獲得条件',
    'travel.badgeMaxLevel': '最高ランクに到達',
    'travel.badgeEvidence': '公開中の内容だけが対象です。削除や非公開にするとランクが下がることがあります。',
    'travel.badge_halong': '龍の舞い降りる湾',
    'travel.badge_terrace': '雲への階段',
    'travel.badge_lungcu': '最北の旗',
    'travel.badge_turtle': '神剣の伝説',
    'travel.badge_hue': '古都の刻印',
    'travel.badge_hoian': 'ランタンの夜',
    'travel.badge_dragon': 'ハン川の火龍',
    'travel.badge_cham': 'チャム塔の謎',
    'travel.badge_cave': '地底の奇観',
    'travel.badge_benthanh': 'サイゴンの鼓動',
    'travel.badge_market': '夜明けの水上市場',
    'travel.badge_pho': 'フォーの魂',
    'travel.badge_coffee': 'ゆっくり落ちる一滴',
    'travel.badge_nonla': 'ノンラーと蓮の香り',
    'travel.badge_drum': 'ドンソンの響き',
    'travel.badge_banhmi': '街角のバインミー',
    'travel.badge_tet': 'テトの団らん',
    'travel.badge_train': '統一鉄道の旅',
    'travel.badge_pass': '雲と風の峠',
    'travel.badge_lighthouse': '故郷の灯台',
    'travel.badge_peak': '天空の頂',
    'travel.badge_sunrise': '最初の夜明け',
    'travel.badge_camp': '焚き火の夜',
    'travel.badge_asean': '東南アジアへ羽ばたく',
    'travel.badge_silk': 'シルクロード',
    'travel.badge_europe': '古きヨーロッパ',
    'travel.badge_story': '旅の語り部',
    'travel.badge_moment': '瞬間ハンター',
    'travel.badge_friends': '四方の仲間',
    'travel.badge_green': '緑の足あと',
    'travel.badgeRule_halong': 'ハロン湾でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_terrace':
        'ムーカンチャイ、サパ、ホアンスーフィー、イーティー、プールオンでチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_lungcu': 'ルンクー旗塔でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_turtle': 'ホアンキエム湖でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_hue': 'フエ王宮でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_hoian': 'ホイアン旧市街でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_dragon': 'ダナンのドラゴン橋でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_cham':
        'チャム塔（ミーソン、ポーナガル、ポークロンガライ、ポーサーヌー、ニャン、ズオンロン、バインイット、ドイ）でチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_cave': 'フォンニャ＝ケバン地域（ソンドン洞窟を含む）でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_benthanh': 'ベンタイン市場でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_market':
        'カイラン、フォンディエン、ガーナム、カイベーのいずれかの水上市場でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_pho': 'ベトナムフォーに触れたチェックインを投稿します。1日につき1回と数えます。',
    'travel.badgeRule_coffee': 'コーヒーに触れたチェックインを投稿します。1日につき1回と数えます。',
    'travel.badgeRule_nonla':
        'チュオン村、タイ湖、キムリエン、ティンタム湖、チャムチムでチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_drum':
        '国立歴史博物館、フン王神社、コーロア、ゴックルー、ドンソンでチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_banhmi': 'バインミーに触れたチェックインを投稿します。1日につき1回と数えます。',
    'travel.badgeRule_tet': '旧正月元日の3日前から6日後までにベトナムでチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_train': '南北線が通る15の省・市でチェックインします。各省・市を1回ずつ数えます。',
    'travel.badgeRule_pass':
        'ハイヴァン、オークイホー、マーピーレン、カウファ、ファディン、カー、ガンの各峠でチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_lighthouse':
        'フーコック、コンダオ、リーソン、カットバ、コートー、フークイ、ナムズー、チャム諸島でチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_peak':
        'ファンシーパン、バーデン、タースア、キークアンサン、ランビアン、チュアチャン、プータレン、ゴックリン、タイコンリンでチェックインします。各地点を1回ずつ数えます。',
    'travel.badgeRule_sunrise':
        'ベトナム時間の4:30〜6:30に、ベトナム沿岸の省・市でチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_camp': 'キャンプに触れたチェックインを投稿します。1日につき1回と数えます。',
    'travel.badgeRule_asean': 'ベトナム以外の東南アジア諸国でチェックインします。各国・地域を1回ずつ数えます。',
    'travel.badgeRule_silk': '東南アジア以外のアジアの国・地域でチェックインします。各国・地域を1回ずつ数えます。',
    'travel.badgeRule_europe': 'ヨーロッパの国でチェックインします。各国・地域を1回ずつ数えます。',
    'travel.badgeRule_story': '200文字以上の旅の話を添えてチェックインします。1投稿につき1回と数えます。',
    'travel.badgeRule_moment': '写真を添えてチェックインします。1日につき1回と数えます。',
    'travel.badgeRule_friends': '共有中で開始済みの旅に、招待を承諾した仲間と参加します。1人につき1回と数えます。',
    'travel.badgeRule_green':
        'クックフオン、カットティエン、バックマー、ヨックドン、チャムチムなど12の国立公園でチェックインします。各地点を1回ずつ数えます。',
  },
  'ko': {
    'travel.badgeBronze': '브론즈',
    'travel.badgeSilver': '실버',
    'travel.badgeGold': '골드',
    'travel.badgePlatinum': '플래티넘',
    'travel.badgeDiamond': '다이아몬드',
    'travel.badgeCondition': '획득 조건',
    'travel.badgeMaxLevel': '최고 등급 달성',
    'travel.badgeEvidence': '공개된 콘텐츠만 집계됩니다. 삭제하거나 숨기면 등급이 내려갈 수 있습니다.',
    'travel.badge_halong': '용이 내려온 만',
    'travel.badge_terrace': '구름으로 가는 계단',
    'travel.badge_lungcu': '최북단의 깃발',
    'travel.badge_turtle': '신검의 전설',
    'travel.badge_hue': '옛 수도의 자취',
    'travel.badge_hoian': '등불의 밤거리',
    'travel.badge_dragon': '한강의 불용',
    'travel.badge_cham': '참탑의 신비',
    'travel.badge_cave': '땅속의 경이',
    'travel.badge_benthanh': '사이공의 맥박',
    'travel.badge_market': '새벽 수상시장',
    'travel.badge_pho': '쌀국수의 혼',
    'travel.badge_coffee': '느긋한 한 방울',
    'travel.badge_nonla': '논라와 연꽃 향기',
    'travel.badge_drum': '동선의 울림',
    'travel.badge_banhmi': '거리의 바인미',
    'travel.badge_tet': '함께하는 뗏',
    'travel.badge_train': '통일열차 여행',
    'travel.badge_pass': '구름과 바람의 고개',
    'travel.badge_lighthouse': '고향의 등대',
    'travel.badge_peak': '하늘 정상 정복',
    'travel.badge_sunrise': '첫 새벽빛',
    'travel.badge_camp': '모닥불의 밤',
    'travel.badge_asean': '동남아로 날갯짓',
    'travel.badge_silk': '실크로드',
    'travel.badge_europe': '고풍스러운 유럽',
    'travel.badge_story': '여행 이야기꾼',
    'travel.badge_moment': '순간 사냥꾼',
    'travel.badge_friends': '사방의 벗',
    'travel.badge_green': '초록 발자국',
    'travel.badgeRule_halong': '하롱베이에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_terrace':
        '무깡짜이, 사파, 호앙수피, 이띠, 푸루옹에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_lungcu': '룽꾸 깃발탑에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_turtle': '호안끼엠 호수에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_hue': '후에 황성에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_hoian': '호이안 옛 거리에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_dragon': '다낭 용다리에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_cham':
        '참탑(미선, 포나가르, 포클롱가라이, 포사이누, 냔, 즈엉롱, 바인잇, 도이)에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_cave': '퐁냐께방 지역(선동 동굴 포함)에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_benthanh': '벤탄 시장에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_market':
        '까이랑, 퐁디엔, 응아남 또는 까이베 수상시장에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_pho': '쌀국수를 언급한 체크인을 올리세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_coffee': '커피를 언급한 체크인을 올리세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_nonla':
        '쯔엉 마을, 서호, 낌리엔, 띤떰 호수, 짬찜에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_drum':
        '국립역사박물관, 훙왕 사원, 꼬로아, 응옥루, 동선에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_banhmi': '바인미를 언급한 체크인을 올리세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_tet': '설날 3일 전부터 6일 후까지 베트남에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_train': '남북선이 지나는 15개 성·시에서 체크인하세요. 성·시마다 한 번 집계됩니다.',
    'travel.badgeRule_pass':
        '하이반, 오꾸이호, 마삐랭, 카우파, 파딘, 까, 응앙 고개에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_lighthouse':
        '푸꾸옥, 꼰다오, 리선, 깟바, 꼬또, 푸꾸이, 남주, 참섬에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_peak':
        '판시판, 바덴, 따쑤어, 끼꽌산, 랑비앙, 쯔어짠, 뿌따렝, 응옥린, 떠이꼰린에서 체크인하세요. 장소마다 한 번 집계됩니다.',
    'travel.badgeRule_sunrise':
        '베트남 시간 오전 4:30~6:30에 베트남 해안 성·시에서 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_camp': '캠핑를 언급한 체크인을 올리세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_asean': '베트남을 제외한 동남아 국가에서 체크인하세요. 국가·지역마다 한 번 집계됩니다.',
    'travel.badgeRule_silk': '동남아를 제외한 아시아 국가·지역에서 체크인하세요. 국가·지역마다 한 번 집계됩니다.',
    'travel.badgeRule_europe': '유럽 국가에서 체크인하세요. 국가·지역마다 한 번 집계됩니다.',
    'travel.badgeRule_story': '200자 이상의 이야기를 담아 체크인하세요. 게시물마다 한 번 집계됩니다.',
    'travel.badgeRule_moment': '사진과 함께 체크인하세요. 하루에 한 번 집계됩니다.',
    'travel.badgeRule_friends':
        '공유되고 시작된 여행을 초대를 수락한 동행과 함께하세요. 사람마다 한 번 집계됩니다.',
    'travel.badgeRule_green':
        '꾹프엉, 깟띠엔, 박마, 욕돈, 짬찜 등 12개 국립공원에서 체크인하세요. 장소마다 한 번 집계됩니다.',
  },
};
