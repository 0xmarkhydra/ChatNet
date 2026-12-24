import type { Quaternion } from './passportTurn'

type Vector = readonly [number, number, number]

/** Direction of the lamp above the desk: up, to the left and towards the viewer. y points down as on the screen. */
const LAMP: Vector = [-0.4, -0.4, 0.82]
/** A mirror facing this way sends the lamp straight to the viewer. */
const GLINT: Vector = [-0.21, -0.21, 0.955]
/** How far the reflection moves over a face when the face turns. */
const TRAVEL = 2.2
const RATIO = 1.42

const dot = (a: Vector, b: Vector) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
const flip = ([x, y, z]: Vector): Vector => [-x, -y, -z]

/** Brightness of a surface compared to one lying flat on the desk: 0 is equal, -1 is unlit, 1 faces the lamp. */
export function brightness(normal: Vector) {
  const light = Math.max(0, dot(normal, LAMP))
  return light < LAMP[2] ? light / LAMP[2] - 1 : (light - LAMP[2]) / (1 - LAMP[2])
}

/** Place of the lamp's reflection on a face, as shares of its width and height. It lies far outside when nothing is reflected. */
export function reflection(across: Vector, down: Vector, normal: Vector) {
  const depth = dot(GLINT, normal)
  if (depth < 0.1) return { x: -9, y: -9 }
  return { x: 0.5 + (TRAVEL * dot(GLINT, across)) / depth, y: 0.5 + (TRAVEL * dot(GLINT, down)) / depth / RATIO }
}

/** The box directions (right, down, towards the viewer) after turning by `q`. */
export function boxAxes([x, y, z, w]: Quaternion): [Vector, Vector, Vector] {
  return [
    [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w)],
    [2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w)],
    [2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y)],
  ]
}

/** CSS variables that light every face of a book turned by `q`. */
export function lightVariables(q: Quaternion) {
  const [right, down, front] = boxAxes(q)
  const sides = { front, back: flip(front), right, left: flip(right), top: flip(down), bottom: down }
  const variables: Record<string, string> = {}
  for (const [name, normal] of Object.entries(sides)) {
    const value = brightness(normal)
    variables[`--${name}-dim`] = Math.max(0, -value).toFixed(3)
    variables[`--${name}-lit`] = Math.max(0, value).toFixed(3)
  }
  for (const [name, normal, across] of [['front', front, right], ['back', sides.back, sides.left]] as const) {
    const { x, y } = reflection(across, down, normal)
    variables[`--${name}-x`] = `${(x * 100).toFixed(1)}%`
    variables[`--${name}-y`] = `${(y * 100).toFixed(1)}%`
  }
  return variables
}

/** Shade of a paper page whose surface has turned by `degrees`, for its front and its back. A steep part also gets less light from the room. */
export function paperShade(degrees: number) {
  const angle = (degrees * Math.PI) / 180
  const normal: Vector = [-Math.sin(angle), 0, Math.cos(angle)]
  return [normal, flip(normal)].map(side => Math.max(0, -brightness(side)) * 0.36 + Math.abs(Math.sin(angle)) * 0.12)
}
