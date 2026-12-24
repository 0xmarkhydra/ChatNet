// Commons photographs under free licences, one per province: [code, author, licence, source page].
const PROVINCES: Record<string, [string, string, string, string]> = {
  "hà nội": ["01", "Jakub Hałun", "CC BY 4.0", "https://commons.wikimedia.org/wiki/File:Main_gate_of_the_Temple_of_Literature,_Hanoi,_Vietnam,_20240123_0929_3068.jpg"],
  "cao bằng": ["04", "jankgo", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Ban_Gioc_-_Detian_Falls2.jpg"],
  "tuyên quang": ["08", "Khánh Hmoong", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Ma_Pi_Leng_Pass_winding_road_Ha_Giang_Vietnam.jpg"],
  "điện biên": ["11", "Adam Jones from Kelowna, BC, Canada", "CC BY-SA 2.0", "https://commons.wikimedia.org/wiki/File:Landscape_on_Edge_of_Dien_Bien_Phu_-_Vietnam_(48168741986).jpg"],
  "lai châu": ["12", "Tiên Ông", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:N%E1%BA%ADm_Ban,_S%C3%ACn_H%E1%BB%93,_Lai_Ch%C3%A2u,_Vietnam_-_panoramio_(2).jpg"],
  "sơn la": ["14", "HaiLit", "CC0", "https://commons.wikimedia.org/wiki/File:On_cloud_in_Ta_Xua.jpg"],
  "lào cai": ["15", "Jakub Hałun", "CC BY 4.0", "https://commons.wikimedia.org/wiki/File:Road_and_paddy_fields_in_Sa_Pa,_Vietnam,_20240126_1202_3586.jpg"],
  "thái nguyên": ["19", "Nguyen Hung Vu", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Nui_Coc_Lake_Tourist_Area,_Thai_Nguyen,_Vietnam_4894.jpg"],
  "lạng sơn": ["20", "Minh Chu", "CC BY-SA 2.0", "https://commons.wikimedia.org/wiki/File:M%E1%BA%ABu_S%C6%A1n.jpg"],
  "quảng ninh": ["22", "Thomas Hirsch / User:Ravn", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:Halong_Bay_in_Vietnam.jpg"],
  "bắc ninh": ["24", "Thang Nguyen from Nottingham, United Kingdom", "CC BY-SA 2.0", "https://commons.wikimedia.org/wiki/File:%C4%90%E1%BB%81n_B%C3%A0_Ch%C3%BAa_Kho.jpg"],
  "phú thọ": ["25", "Hoangvantoanajc", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:%C4%90%E1%BB%81n_H%C3%B9ng.JPG"],
  "hải phòng": ["31", "Saaremees", "CC BY-SA 4.0", "https://commons.wikimedia.org/wiki/File:Lan_Ha_Bay-Cat_Ba_Vietnam-Andres_Larin.jpg"],
  "hưng yên": ["33", "Nguyễn Thanh Quang", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:V%C4%83n_mi%E1%BA%BFu_X%C3%ADch_%C4%90%E1%BA%B1ng_02.JPG"],
  "ninh bình": ["37", "Jakub Hałun", "CC BY 4.0", "https://commons.wikimedia.org/wiki/File:Trang_An_Landscape_Complex,_Ninh_Binh_Province,_Vietnam,_20240202_1456_5313.jpg"],
  "thanh hóa": ["38", "Loi Nguyen Duc", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Ho_dynasty%27s_citadel,_Vietnam.jpg"],
  "nghệ an": ["40", "Khoitran1957", "CC BY-SA 4.0", "https://commons.wikimedia.org/wiki/File:Cua_Lo_Beach.jpg"],
  "hà tĩnh": ["42", "Nguyễn Đông Sơn", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:T%C3%A0u_SE8,_%C4%91i_qua_H%C3%A0_T%C4%A9nh.JPG"],
  "quảng trị": ["44", "[Tycho] talk , http://shansov.net", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:Phong_Nha-Ke_Bang_cave3.jpg"],
  "huế": ["46", "This Photo was taken by Supanut Arunoprayote . Feel free to ", "CC BY 4.0", "https://commons.wikimedia.org/wiki/File:Gate_in_Imperial_City,_Hu%E1%BA%BF_(III).jpg"],
  "đà nẵng": ["48", "Shenzybaby", "CC0", "https://commons.wikimedia.org/wiki/File:Dragon_Bridge,_Da_Nang,_2026_04_30_Reunification_Day_anniversary.jpg"],
  "quảng ngãi": ["51", "Kim Yong Soo/Doosan …", "CC BY 3.0", "https://commons.wikimedia.org/wiki/File:Ly_Son_Island_01_-_panoramio.jpg"],
  "gia lai": ["52", "Lê Hồ Bắc", "CC BY-SA 4.0", "https://commons.wikimedia.org/wiki/File:Ky_Co_beach,_Quy_Nhon_city,_Binh_Dinh_province,_Vietnam.jpg"],
  "khánh hòa": ["56", "Christophe95", "CC BY-SA 4.0", "https://commons.wikimedia.org/wiki/File:Nha_Trang_Beach_10.jpg"],
  "đắk lắk": ["66", "Sketyl none", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Dray_Nur_Waterfall_(49483244536).jpg"],
  "lâm đồng": ["68", "P. Hughes", "CC BY 4.0", "https://commons.wikimedia.org/wiki/File:Da_Lat_-_Xuan_Huong_Lake.jpg"],
  "đồng nai": ["75", "Vyacheslav Argenberg", "CC BY 2.0", "https://commons.wikimedia.org/wiki/File:Cat_Tien_National_Park,_Vietnam.jpg"],
  "hồ chí minh": ["79", "Tran Van Ngoc", "CC0", "https://commons.wikimedia.org/wiki/File:Ho_Chi_Minh_City_Skyline_at_Night.jpg"],
  "tây ninh": ["80", "Mussi Katz", "Public domain", "https://commons.wikimedia.org/wiki/File:Cao_Dai_Holy_See,_Tay_Ninh.jpg"],
  "đồng tháp": ["82", "Quoilp at Vietnamese Wikipedia", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:%C4%90%E1%BB%93ng_c%E1%BB%8F_v%C3%A0_chim_n%C6%B0%E1%BB%9Bc.jpg"],
  "vĩnh long": ["86", "No machine-readable author provided. Mukerjee assumed (based", "CC BY-SA 3.0", "https://commons.wikimedia.org/wiki/File:IMG_8831_my-thuan-bridge-from-vinh-long.jpg"],
  "an giang": ["91", "Elmschrat", "CC0", "https://commons.wikimedia.org/wiki/File:1_Phu_Quoc_beach_Saigon_Phu_Quoc_Resort_and_Spa.jpg"],
  "cần thơ": ["92", "Christophe95", "CC BY-SA 4.0", "https://commons.wikimedia.org/wiki/File:Cai_Rang_Floating_Market_1.jpg"],
  "cà mau": ["96", "Ctvn wikiviet", "Public domain", "https://commons.wikimedia.org/wiki/File:Mui_Ca_Mau_005.JPG"],
}

// Towns that the province photo actually shows.
const ALIASES: Record<string, string> = {
  'hanoi': 'hà nội', 'tp. hồ chí minh': 'hồ chí minh', 'thành phố hồ chí minh': 'hồ chí minh', 'sài gòn': 'hồ chí minh',
  'thừa thiên huế': 'huế', 'đà lạt': 'lâm đồng', 'sa pa': 'lào cai', 'sapa': 'lào cai', 'hạ long': 'quảng ninh',
  'phú quốc': 'an giang', 'nha trang': 'khánh hòa',
}

export type SamplePhoto = { src: string; author: string; license: string; sourceUrl: string }

const HOI_AN: SamplePhoto = { src: '/places/Q25418139.jpg', author: 'Ryan Milani', license: 'CC BY-SA 2.0', sourceUrl: 'https://commons.wikimedia.org/wiki/File:Boat_by_the_water_-_Hoi_An_(16922189291).jpg' }

export function samplePhoto(destination: string): SamplePhoto | undefined {
  for (const part of destination.normalize('NFC').toLowerCase().split(',')) {
    const name = part.trim()
    if (name === 'hội an') return HOI_AN
    const found = PROVINCES[ALIASES[name] ?? name]
    if (found) {
      const [code, author, license, sourceUrl] = found
      return { src: `/places/provinces/${code}.jpg`, author, license, sourceUrl }
    }
  }
}
