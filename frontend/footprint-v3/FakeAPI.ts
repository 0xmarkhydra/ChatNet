// Preview-only fixtures. Never import this file into production source.
const provinces = [
  ['01','Hà Nội'],['04','Cao Bằng'],['08','Tuyên Quang'],['11','Điện Biên'],
  ['12','Lai Châu'],['14','Sơn La'],['15','Lào Cai'],['19','Thái Nguyên'],
  ['20','Lạng Sơn'],['22','Quảng Ninh'],['24','Bắc Ninh'],['25','Phú Thọ'],
  ['31','Hải Phòng'],['33','Hưng Yên'],['37','Ninh Bình'],['38','Thanh Hóa'],
  ['40','Nghệ An'],['42','Hà Tĩnh'],['44','Quảng Trị'],['46','Huế'],
  ['48','Đà Nẵng'],['51','Quảng Ngãi'],['52','Gia Lai'],['56','Khánh Hòa'],
  ['66','Đắk Lắk'],['68','Lâm Đồng'],['75','Đồng Nai'],['79','Hồ Chí Minh'],
  ['80','Tây Ninh'],['82','Đồng Tháp'],['86','Vĩnh Long'],['91','An Giang'],
  ['92','Cần Thơ'],['96','Cà Mau'],
].map(([code,name])=>({code,name}))
const catalogVersion='VN-2025-07-01'
const geographyVersion='hdx-vnm-2026-12-08_ne-datahub-2026-12-10'
const mockVisit=(code:string,date:string)=>({code,firstVisitedAt:date+'T00:00:00Z'})
const provinceVisits=[
  mockVisit('01','2026-01-10'),mockVisit('22','2026-02-14'),mockVisit('37','2026-03-08'),
  mockVisit('15','2026-03-28'),mockVisit('46','2026-05-02'),mockVisit('48','2026-05-05'),
  mockVisit('56','2026-06-20'),mockVisit('68','2026-07-17'),mockVisit('79','2026-08-02'),
  mockVisit('92','2026-09-02'),mockVisit('96','2026-09-04'),mockVisit('31','2026-11-21'),
]
const countryVisits=[
  mockVisit('VN','2026-01-10'),mockVisit('TH','2026-04-12'),mockVisit('SG','2026-06-04'),
  mockVisit('JP','2026-10-15'),mockVisit('KR','2026-11-04'),
]
const mockTrip=(id:string,title:string,destination:string,startDate:string,endDate:string,current=false)=>({id,title,destination,startDate,endDate,shared:true,current,lookingForCompanion:false})
const trips=[
  mockTrip('demo-06','Cuối tuần bên vịnh','Hạ Long, Quảng Ninh','2026-12-10','2026-12-13',true),
  mockTrip('demo-05','Mùa thu ở Seoul','Seoul, Hàn Quốc','2026-11-04','2026-11-09'),
  mockTrip('demo-04','Một tuần ở Nhật Bản','Tokyo, Kyoto','2026-10-15','2026-10-22'),
  mockTrip('demo-03','Miền Tây mùa nước nổi','Cần Thơ, Cà Mau','2026-09-02','2026-09-06'),
  mockTrip('demo-02','Trốn phố lên cao nguyên','Đà Lạt, Lâm Đồng','2026-07-17','2026-07-20'),
  mockTrip('demo-01','Dọc miền Trung','Huế, Đà Nẵng, Khánh Hòa','2026-05-02','2026-05-09'),
]
export const fakeCatalog=()=>({version:catalogVersion,provincesTotal:provinces.length,provinces:structuredClone(provinces)})
export const fakePassport=(owner:boolean)=>({
  isOwner:owner,visibility:'details' as const,geographyStatus:'ready' as const,
  catalogVersion,geographyVersion,provincesVisited:provinceVisits.length,provincesTotal:provinces.length,
  countriesCount:countryVisits.length,tripsCount:trips.length,tripsThisMonth:1,
  provinces:structuredClone(provinceVisits),countries:structuredClone(countryVisits),
  trips:structuredClone(trips),currentTrip:structuredClone(trips[0]),
  badges:['first_checkin','ten_provinces','three_countries','five_shared_trips'],
})
export const fakeTrips=(after?:string)=>({trips:after?[]:structuredClone(trips),nextCursor:null})

// UI-only mock check-ins, independent from the real feed and write endpoints.
const demoCheckins = [
  {id:'mock-checkin-1',title:'Buổi sáng trên vịnh',place:'Hạ Long, Quảng Ninh',date:'2026-12-10',scene:'bay',caption:'Một buổi sáng yên bình giữa những dãy núi đá và mặt nước xanh.'},
  {id:'mock-checkin-2',title:'Mùa thu ở Seoul',place:'Gyeongbokgung, Seoul',date:'2026-11-06',scene:'seoul',caption:'Dạo quanh cung điện và ngắm những tán lá chuyển màu.'},
  {id:'mock-checkin-3',title:'Một ngày ở Kyoto',place:'Kyoto, Nhật Bản',date:'2026-10-19',scene:'japan',caption:'Những con phố nhỏ và mái nhà cổ trong chuyến đi Nhật Bản.'},
  {id:'mock-checkin-4',title:'Chợ nổi buổi sớm',place:'Cái Răng, Cần Thơ',date:'2026-09-03',scene:'river',caption:'Một buổi sáng lênh đênh trên sông, thưởng thức trái cây miền Tây.'},
  {id:'mock-checkin-5',title:'Chạm vào mây',place:'Đà Lạt, Lâm Đồng',date:'2026-07-18',scene:'forest',caption:'Không khí mát lành và những rừng thông trên cao nguyên.'},
  {id:'mock-checkin-6',title:'Hoàng hôn bên biển',place:'Đà Nẵng',date:'2026-05-06',scene:'coast',caption:'Kết thúc một ngày khám phá miền Trung bên bờ biển.'},
] as const
export const fakeCheckins=()=>structuredClone(demoCheckins)
export const fakeTripCovers:Record<string,string>={'demo-06':'bay','demo-05':'seoul','demo-04':'japan','demo-03':'river','demo-02':'forest','demo-01':'coast'}
