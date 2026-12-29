// Editorial sample content from the Journey prototype; months and stays are not verified.
const PLACES = [
  { code: '01', name: 'Hà Nội', spot: 'Hồ Gươm', best: [10, 11], stay: '2–3' },
  { code: '22', name: 'Quảng Ninh', spot: 'Vịnh Hạ Long', best: [10, 11, 12, 1, 2, 3, 4], stay: '2' },
  { code: '46', name: 'Huế', spot: 'Đại Nội', best: [1, 2, 3, 4], stay: '2' },
  { code: '48', name: 'Hội An', spot: 'Phố cổ', best: [2, 3, 4], stay: '2–3' },
  { code: '68', name: 'Đà Lạt', spot: 'Đồi Đa Phú', best: [12, 1, 2, 3], stay: '2–3' },
  { code: '56', name: 'Nha Trang', spot: 'Bãi biển', best: [1, 2, 3, 4, 5, 6, 7, 8], stay: '3' },
  { code: '37', name: 'Ninh Bình', spot: 'Tràng An', best: [1, 2, 3, 5, 6], stay: '2' },
  { code: '15', name: 'Lào Cai', spot: 'Sa Pa', best: [9, 10, 3, 4], stay: '3' },
  { code: '91', name: 'An Giang', spot: 'Phú Quốc', best: [11, 12, 1, 2, 3, 4], stay: '4' },
  { code: '92', name: 'Cần Thơ', spot: 'Chợ nổi Cái Răng', best: [6, 7, 8], stay: '2' },
] as const

/** Code of the editorial place a trip goes to; only those have suggested activities. */
export const todoCode = (destination: string) => {
  const name = destination.split(',')[0].trim()
  return PLACES.find(place => place.name === name || place.spot === name)?.code
}

export const placeThemes = {
  all: PLACES.map(place => place.code),
  sea: ['22', '56', '91'],
  hill: ['68', '15', '37'],
  old: ['46', '48', '01'],
  town: ['01', '92', '48'],
} as const
export type PlaceTheme = keyof typeof placeThemes

/** Months (1–12) until the next good one; a place without data sorts last with wait 99. */
function season(best: readonly number[], month: number) {
  const wait = best.length ? Math.min(...best.map(value => (value - month + 12) % 12)) : 99
  return { best, wait, from: (month - 1 + wait) % 12 + 1 }
}

export const placeSeason = (code: string, month: number) => season(PLACES.find(place => place.code === code)?.best ?? [], month)

/** Every editorial place of a theme, those in season or closest to it first. */
export function themePlaces(theme: PlaceTheme, month: number) {
  const codes: readonly string[] = placeThemes[theme]
  return PLACES.filter(place => codes.includes(place.code))
    .map(place => ({ ...place, ...season(place.best, month) }))
    .sort((a, b) => a.wait - b.wait)
}

/** Unvisited places, those in season or closest to it first. */
export function placeSuggestions(exclude: ReadonlySet<string>, month: number) {
  return PLACES.filter(place => !exclude.has(place.code))
    .map(place => ({ ...place, ...season(place.best, month) }))
    .sort((a, b) => a.wait - b.wait)
    .slice(0, 3)
}
