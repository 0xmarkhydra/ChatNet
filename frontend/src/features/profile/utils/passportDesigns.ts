export const PASSPORT_REGIONS = ['north', 'central', 'south'] as const
export type PassportRegion = typeof PASSPORT_REGIONS[number]
export type PassportDesign = { id: string; name: string; landmark: string; code: string; accent: string; region: PassportRegion; image: string; stamp: string }

const images = import.meta.glob<string>('../assets/provinces/*.jpg', { eager: true, query: '?url', import: 'default' })
const stamps = import.meta.glob<string>('../assets/stamps/*.svg', { eager: true, query: '?url', import: 'default' })

const countryStamps = import.meta.glob<string>('../assets/stamps/world/*.svg', { eager: true, query: '?url', import: 'default' })

/** Undefined for places without a drawing, such as Hong Kong or Greenland. */
export const findCountryStamp = (code: string): string | undefined => countryStamps[`../assets/stamps/world/${code}.svg`]

/** Province code, name, landmark, airport or short code, accent colour and region. The mobile app has the same list. */
const PROVINCES: readonly (readonly [string, string, string, string, string, PassportRegion])[] = [
  ['01', 'Hà Nội', 'Hồ Hoàn Kiếm · Tháp Rùa', 'HAN', 'var(--color-amber-300)', 'north'],
  ['04', 'Cao Bằng', 'Thác Bản Giốc', 'CBG', 'var(--color-cyan-300)', 'north'],
  ['08', 'Tuyên Quang', 'Hồ Na Hang', 'TQG', 'var(--color-teal-300)', 'north'],
  ['11', 'Điện Biên', 'Đèo Pha Đin', 'DIN', 'var(--color-orange-300)', 'north'],
  ['12', 'Lai Châu', 'Đèo Ô Quy Hồ', 'LCH', 'var(--color-violet-300)', 'north'],
  ['14', 'Sơn La', 'Đồi chè Mộc Châu', 'SLA', 'var(--color-emerald-300)', 'north'],
  ['15', 'Lào Cai', 'Đỉnh Fansipan · Sa Pa', 'SAP', 'var(--color-amber-200)', 'north'],
  ['19', 'Thái Nguyên', 'Hồ Núi Cốc', 'TNG', 'var(--color-indigo-300)', 'north'],
  ['20', 'Lạng Sơn', 'Đỉnh Mẫu Sơn', 'LSN', 'var(--color-violet-200)', 'north'],
  ['22', 'Quảng Ninh', 'Vịnh Hạ Long', 'VDO', 'var(--color-teal-400)', 'north'],
  ['24', 'Bắc Ninh', 'Thuyền đèn Quan họ', 'BNH', 'var(--color-amber-300)', 'north'],
  ['25', 'Phú Thọ', 'Đền Hùng', 'PTH', 'var(--color-amber-400)', 'north'],
  ['31', 'Hải Phòng', 'Vịnh Cát Bà', 'HPH', 'var(--color-cyan-400)', 'north'],
  ['33', 'Hưng Yên', 'Đầm sen cổ tự', 'HYN', 'var(--color-pink-300)', 'north'],
  ['37', 'Ninh Bình', 'Tràng An', 'NBH', 'var(--color-teal-300)', 'north'],
  ['38', 'Thanh Hóa', 'Ruộng bậc thang Pù Luông', 'THD', 'var(--color-yellow-300)', 'central'],
  ['40', 'Nghệ An', 'Làng Sen hoàng hôn', 'VII', 'var(--color-pink-300)', 'central'],
  ['42', 'Hà Tĩnh', 'Dãy Hồng Lĩnh', 'HTH', 'var(--color-blue-300)', 'central'],
  ['44', 'Quảng Trị', 'Cầu Hiền Lương', 'QTI', 'var(--color-amber-300)', 'central'],
  ['46', 'Huế', 'Chùa Thiên Mụ · Sông Hương', 'HUI', 'var(--color-violet-300)', 'central'],
  ['48', 'Đà Nẵng', 'Cầu Rồng · Sông Hàn', 'DAD', 'var(--color-amber-400)', 'central'],
  ['51', 'Quảng Ngãi', 'Vách đá Lý Sơn', 'VCL', 'var(--color-sky-300)', 'central'],
  ['52', 'Gia Lai', 'Biển Hồ Pleiku', 'PXU', 'var(--color-blue-300)', 'central'],
  ['56', 'Khánh Hòa', 'Vịnh Nha Trang', 'CXR', 'var(--color-sky-400)', 'central'],
  ['66', 'Đắk Lắk', 'Cao nguyên cà phê', 'BMV', 'var(--color-emerald-300)', 'central'],
  ['68', 'Lâm Đồng', 'Rừng thông Đà Lạt', 'DLI', 'var(--color-indigo-300)', 'central'],
  ['75', 'Đồng Nai', 'Hồ Trị An', 'DNI', 'var(--color-orange-300)', 'south'],
  ['79', 'Hồ Chí Minh', 'Sông Sài Gòn · Landmark 81', 'SGN', 'var(--color-amber-300)', 'south'],
  ['80', 'Tây Ninh', 'Núi Bà Đen', 'TNH', 'var(--color-violet-300)', 'south'],
  ['82', 'Đồng Tháp', 'Đầm sen Tràm Chim', 'DTH', 'var(--color-pink-300)', 'south'],
  ['86', 'Vĩnh Long', 'Rạch dừa miền Tây', 'VLG', 'var(--color-orange-300)', 'south'],
  ['91', 'An Giang', 'Cánh đồng Tà Pạ', 'AGI', 'var(--color-yellow-300)', 'south'],
  ['92', 'Cần Thơ', 'Chợ nổi Cái Răng', 'VCA', 'var(--color-amber-400)', 'south'],
  ['96', 'Cà Mau', 'Mũi Cà Mau · Rừng đước', 'CAH', 'var(--color-emerald-400)', 'south'],
]

export const PASSPORT_DESIGNS: PassportDesign[] = PROVINCES.map(([id, name, landmark, code, accent, region]) =>
  ({ id, name, landmark, code, accent, region, image: images[`../assets/provinces/${id}.jpg`], stamp: stamps[`../assets/stamps/${id}.svg`] }))

/** Undefined is the standard blue passport. */
export const findPassportDesign = (id: string | null) => PASSPORT_DESIGNS.find(design => design.id === id)

/** Colours of both covers, the spine and the board edges, as CSS variables. */
export function coverColours(design: PassportDesign | undefined) {
  const cover = design ? `color-mix(in srgb, ${design.accent} 40%, var(--color-slate-950))` : 'var(--color-blue-800)'
  return { '--cover': cover, '--cover-edge': design ? `color-mix(in srgb, ${cover} 65%, var(--color-slate-950))` : 'var(--color-blue-900)' }
}
