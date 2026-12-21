import type { Place } from '@/shared/api/places'

// Match the post filters accepted by the place posts endpoint.
export const placeCategories = ['experience','food','stay','scenery','qa'] as const
export type PlaceCategory = typeof placeCategories[number]
const topics:Record<PlaceCategory,string[]> = {
  experience:['travel','guides','life','culture'], food:['food'], stay:['stay'], scenery:['nature','creative'], qa:['qa'],
}

export function matchesPlaceCategory(place:Place, category:PlaceCategory) {
  return place.categories?.some(key => topics[category].includes(key)) ?? false
}
