-- Province codes match Travel Passport VN-2025-07-01. Representative points
-- derived from bundled GSO / OCHA HDX-VNM boundaries (CC BY-IGO, see traveldata/README.md).
-- Other points use Wikidata structured data (CC0), identified by source QID.
CREATE TABLE IF NOT EXISTS places (
 id text PRIMARY KEY, name text NOT NULL, kind text NOT NULL CHECK (kind IN ('province','area','poi')),
 province_code text NOT NULL, latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
 aliases text NOT NULL DEFAULT '', source text NOT NULL
);
INSERT INTO places(id,name,kind,province_code,latitude,longitude,aliases,source) VALUES
 ('vn-01','Hà Nội','province','01',20.97485,105.65274,'Ha Noi Hanoi HN 河内 ハノイ 하노이','HDX-VNM'),
 ('vn-04','Cao Bằng','province','04',22.73824,106.04876,'','HDX-VNM'),
 ('vn-08','Tuyên Quang','province','08',22.44517,104.96669,'','HDX-VNM'),
 ('vn-11','Điện Biên','province','11',21.80934,102.86995,'','HDX-VNM'),
 ('vn-12','Lai Châu','province','12',22.25006,103.15288,'','HDX-VNM'),
 ('vn-14','Sơn La','province','14',21.30205,104.10743,'','HDX-VNM'),
 ('vn-15','Lào Cai','province','15',22.08279,104.31560,'','HDX-VNM'),
 ('vn-19','Thái Nguyên','province','19',22.03350,105.83901,'','HDX-VNM'),
 ('vn-20','Lạng Sơn','province','20',21.89344,106.72964,'','HDX-VNM'),
 ('vn-22','Quảng Ninh','province','22',21.23911,107.26289,'','HDX-VNM'),
 ('vn-24','Bắc Ninh','province','24',21.29792,106.45733,'','HDX-VNM'),
 ('vn-25','Phú Thọ','province','25',21.01233,105.30334,'','HDX-VNM'),
 ('vn-31','Hải Phòng','province','31',20.91764,106.51437,'Haiphong Hai Phong 海防 ハイフォン 하이퐁','HDX-VNM'),
 ('vn-33','Hưng Yên','province','33',20.62470,106.27538,'','HDX-VNM'),
 ('vn-37','Ninh Bình','province','37',20.29607,106.06688,'','HDX-VNM'),
 ('vn-38','Thanh Hóa','province','38',19.97837,105.25817,'','HDX-VNM'),
 ('vn-40','Nghệ An','province','40',19.27625,104.84067,'','HDX-VNM'),
 ('vn-42','Hà Tĩnh','province','42',18.33850,105.80557,'','HDX-VNM'),
 ('vn-44','Quảng Trị','province','44',17.19479,106.49916,'','HDX-VNM'),
 ('vn-46','Huế','province','46',16.36845,107.61459,'Hue 顺化 フエ 후에','HDX-VNM'),
 ('vn-48','Đà Nẵng','province','48',15.58343,107.97698,'Danang Da Nang 岘港 ダナン 다낭','HDX-VNM'),
 ('vn-51','Quảng Ngãi','province','51',14.67539,108.21016,'','HDX-VNM'),
 ('vn-52','Gia Lai','province','52',13.84957,108.37411,'','HDX-VNM'),
 ('vn-56','Khánh Hòa','province','56',12.08800,109.00660,'','HDX-VNM'),
 ('vn-66','Đắk Lắk','province','66',12.92792,108.47196,'','HDX-VNM'),
 ('vn-68','Lâm Đồng','province','68',11.69045,108.04101,'','HDX-VNM'),
 ('vn-75','Đồng Nai','province','75',11.43876,106.99551,'','HDX-VNM'),
 ('vn-79','Hồ Chí Minh','province','79',10.87372,106.83237,'TPHCM TP HCM HCMC Ho Chi Minh City Sai Gon Saigon 胡志明市 ホーチミン 호찌민','HDX-VNM'),
 ('vn-80','Tây Ninh','province','80',11.08709,106.12428,'','HDX-VNM'),
 ('vn-82','Đồng Tháp','province','82',10.52784,105.99783,'','HDX-VNM'),
 ('vn-86','Vĩnh Long','province','86',9.93486,106.23678,'','HDX-VNM'),
 ('vn-91','An Giang','province','91',10.17238,105.00895,'','HDX-VNM'),
 ('vn-92','Cần Thơ','province','92',9.78434,105.77570,'Cantho Can Tho 芹苴 カントー 껀터','HDX-VNM'),
 ('vn-96','Cà Mau','province','96',9.10010,105.28294,'','HDX-VNM'),
 ('wd-Q135786568','Hoàn Kiếm','area','01',21.02858,105.85061,'Hoan Kiem 还剑','Q135786568'),
 ('wd-Q1134533','Tháp Rùa','poi','01',21.02778,105.85222,'Turtle Tower Hoan Kiem Hồ Gươm 龟塔','Q1134533'),
 ('wd-Q10752403','Cầu Thê Húc','poi','01',21.03075,105.8528,'The Huc Bridge Hồ Hoàn Kiếm Hồ Gươm 栖旭桥','Q10752403'),
 ('wd-Q3232879','Chợ Bến Thành','poi','79',10.77252,106.69802,'Ben Thanh Market 滨城市场 ベンタイン市場 벤탄시장','Q3232879'),
 ('wd-Q25418139','Phố cổ Hội An','area','48',15.87722,108.32917,'Hoi An Ancient Town Hoian Quảng Nam 会安古城 ホイアン 호이안','Q25418139'),
 ('wd-Q25281','Đà Lạt','area','68',11.94,108.4375,'Dalat Da Lat 大叻 ダラット 달랏','Q25281'),
 ('wd-Q10748819','Chợ Đà Lạt','poi','68',11.94295,108.43682,'Da Lat Market Dalat Market 大叻市场','Q10748819'),
 ('wd-Q7395483','Sa Pa','area','15',22.3357,103.84169,'Sapa 沙巴 サパ 사파','Q7395483'),
 ('wd-Q190128','Vịnh Hạ Long','poi','22',20.9,107.2,'Ha Long Bay Halong Bay 下龙湾 ハロン湾 하롱베이','Q190128'),
 ('wd-Q146695','Phú Quốc','area','91',10.23333,103.95,'Phu Quoc Island Phuquoc Kiên Giang 富国岛 フーコック 푸꾸옥','Q146695')
ON CONFLICT(id) DO NOTHING;

-- No backfill from GPS, profile, private trips or free text.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS place_id text REFERENCES places(id);
CREATE INDEX IF NOT EXISTS public_place_posts ON posts(place_id,id DESC)
 WHERE place_id IS NOT NULL AND visibility='public' AND community_id IS NULL;
CREATE TABLE IF NOT EXISTS saved_places (
 user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 place_id text NOT NULL REFERENCES places(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(user_id,place_id)
);
CREATE TABLE IF NOT EXISTS place_feedback (
 id bigserial UNIQUE, revision bigint NOT NULL DEFAULT 1,
 reviewed_by bigint REFERENCES users(id) ON DELETE SET NULL, reviewed_at timestamptz,
 decision text CHECK (decision IN ('alias','dismiss','verified')),
 user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 place_id text NOT NULL REFERENCES places(id) ON DELETE CASCADE,
 note text NOT NULL CHECK (char_length(note) BETWEEN 5 AND 500),
 updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(user_id,place_id)
);
CREATE INDEX IF NOT EXISTS place_feedback_pending ON place_feedback(updated_at,id) WHERE reviewed_at IS NULL;
