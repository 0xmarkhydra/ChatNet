import type { TravelPassport } from '../api/travelPassport'
export function travelBadgeProgress(code: string, data: TravelPassport) {
  const provinces = data.provincesVisited, countries = data.countriesCount
  const ready = data.geographyStatus === 'ready'
  let current: number | null = null
  let total: number | null = null
  switch (code) {
    case 'first_checkin': total = 1; current = (provinces ?? 0) > 0 || (countries ?? 0) > 0 ? 1 : ready && provinces != null && countries != null ? 0 : null; break
    case 'ten_provinces': current = ready ? provinces : null; total = 10; break
    case 'all_vietnam': current = ready ? provinces : null; total = data.provincesTotal; break
    case 'three_countries': current = ready ? countries : null; total = 3; break
    case 'five_shared_trips': current = data.tripsCount; total = 5; break
  }
  if (total == null || total <= 0) return null
  if (data.badges?.includes(code)) return { current: total, total }
  return current == null ? null : { current: Math.min(total, Math.max(0, current)), total }
}
