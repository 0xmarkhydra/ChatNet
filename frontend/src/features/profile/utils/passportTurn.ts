/** Page number of the closed passport book. */
export const CLOSED = -1

/** How far the spine edge of a paper page runs ahead of its free edge, in degrees. */
const CURL = 45

export type Quaternion = readonly [number, number, number, number]

/** Leaves needed for the pages. A leaf is one sheet with a front and a back; the two covers are leaves of their own. */
export const leafCount = (pages: number, spread: boolean) => (spread ? pages / 2 : pages) + 2

/** Number of leaves already turned to the left when `page` is visible. */
export function turnedLeaves(page: number, pages: number, spread: boolean) {
  if (page < 0) return 0
  return spread ? Math.floor((page + 1) / 2) + 1 : page + 1
}

/** First visible page after `turned` leaves lie on the left. Turning the last leaf closes the book. Single pages end with the inside of the back cover, one past the last page. */
export function pageAfter(turned: number, pages: number, spread: boolean) {
  if (turned <= 0 || turned >= leafCount(pages, spread)) return CLOSED
  return spread ? Math.max(0, turned * 2 - 3) : turned - 1
}

/** Angles of a turning leaf at `progress` (0 right, 1 left). Rigid leaves do not bend. */
export function leafPose(progress: number, strips: number) {
  const lift = Math.sin(Math.PI * progress)
  const lead = strips > 1 ? CURL * lift : 0
  return { spine: -(180 * progress + lead), bend: strips > 1 ? (2 * lead) / (strips - 1) : 0, lift }
}

export const easeInOut = (t: number) => (t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2)

/** Turns the closed book by a pointer move, in the direction of the pointer. */
export function tumble([x, y, z, w]: Quaternion, dx: number, dy: number): Quaternion {
  const distance = Math.hypot(dx, dy)
  if (!distance) return [x, y, z, w]
  const half = distance / 180
  const s = Math.sin(half) / distance
  const ax = -dy * s, ay = dx * s, aw = Math.cos(half)
  return [aw * x + ax * w + ay * z, aw * y - ax * z + ay * w, aw * z + ax * y - ay * x, aw * w - ax * x - ay * y]
}

/** Axis and shortest angle in degrees, ready for rotate3d(). */
export function axisAngle([x, y, z, w]: Quaternion) {
  const sign = w < 0 ? -1 : 1
  const angle = (2 * Math.acos(Math.min(1, w * sign)) * 180) / Math.PI
  return angle < 0.01 ? { axis: [0, 1, 0], angle: 0 } : { axis: [x * sign, y * sign, z * sign], angle }
}
