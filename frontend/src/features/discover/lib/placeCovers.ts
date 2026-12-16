import bay from '@/shared/assets/travel/p1.webp'
import beach from '@/shared/assets/travel/p5.webp'
import bike from '@/shared/assets/travel/bike.webp'
import bridge from '@/shared/assets/travel/p3.webp'
import lake from '@/shared/assets/travel/p0.webp'
import lanterns from '@/shared/assets/travel/street.webp'
import oldTown from '@/shared/assets/travel/yellow.webp'
import sunrise from '@/shared/assets/travel/sun.webp'

const covers = [sunrise, bay, bike, lanterns, beach, bridge, oldTown, lake]

/** Stable cover art so a place keeps the same image between visits. */
export function placeCover(id: string): string {
  let hash = 0
  for (let index = 0; index < id.length; index += 1) hash = (hash * 31 + id.charCodeAt(index)) | 0
  return covers[Math.abs(hash) % covers.length]
}
