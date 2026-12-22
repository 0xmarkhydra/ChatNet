import type { TravelBadgeLevel, TravelPassport } from '../api/travelPassport'

export const travelBadgeCodes = [
  'halong', 'terrace', 'lungcu', 'turtle', 'hue', 'hoian', 'dragon', 'cham', 'cave', 'benthanh',
  'market', 'pho', 'coffee', 'nonla', 'drum', 'banhmi', 'tet', 'train', 'pass', 'lighthouse',
  'peak', 'sunrise', 'camp', 'asean', 'silk', 'europe', 'story', 'moment', 'friends', 'green',
] as const
export type TravelBadgeCode = (typeof travelBadgeCodes)[number]
export type TravelBadge = Omit<TravelBadgeLevel, 'code'> & { code: TravelBadgeCode }

export const travelLevelNames = [
  'profile.badgeBronze', 'profile.badgeSilver', 'profile.badgeGold', 'profile.badgePlatinum', 'profile.badgeDiamond',
] as const

const known = new Set<string>(travelBadgeCodes)

/** Drops codes this client has no artwork or copy for. */
export function travelBadges(data: TravelPassport): TravelBadge[] {
  return (data.badgeLevels ?? []).filter((badge): badge is TravelBadge => known.has(badge.code))
}

export function earnedTravelBadges(data: TravelPassport): TravelBadge[] {
  return travelBadges(data).filter((badge) => badge.level > 0).sort((a, b) => b.level - a.level)
}
