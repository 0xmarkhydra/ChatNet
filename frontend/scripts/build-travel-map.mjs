// Display-only geometry derived from the reviewed backend snapshot. No network access.
import { readFileSync, writeFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
import { createHash } from 'node:crypto'

const source = new URL('../../backend/cmd/feed/traveldata/boundaries.geojson.gz', import.meta.url)
const target = new URL('../src/features/profile/assets/travel-boundaries.json', import.meta.url)
const compressed = readFileSync(source)
const sha = createHash('sha256').update(compressed).digest('hex')
const doc = JSON.parse(gunzipSync(compressed))
if (doc.type !== 'FeatureCollection' || !doc.version || !doc.catalogVersion) throw new Error('Invalid snapshot')

function distanceSquared(p, a, b) {
  const dx = b[0] - a[0], dy = b[1] - a[1]
  const length = dx * dx + dy * dy
  const t = length ? Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length)) : 0
  return (p[0] - a[0] - t * dx) ** 2 + (p[1] - a[1] - t * dy) ** 2
}
function simplify(points, tolerance) {
  const keep = new Uint8Array(points.length)
  keep[0] = keep[points.length - 1] = 1
  const stack = [[0, points.length - 1]]
  while (stack.length) {
    const [first, last] = stack.pop()
    let best = tolerance ** 2, index = -1
    for (let i = first + 1; i < last; i++) {
      const d = distanceSquared(points[i], points[first], points[last])
      if (d > best) { best = d; index = i }
    }
    if (index !== -1) { keep[index] = 1; stack.push([first, index], [index, last]) }
  }
  const reduced = points.filter((_, i) => keep[i])
  return reduced.length >= 4 ? reduced : tolerance > 0.000001 ? simplify(points, tolerance / 4) : points
}
const maps = { world: [], vietnam: [] }
const bounds = [Infinity, Infinity, -Infinity, -Infinity]
for (const feature of doc.features) {
  const { countryCode, provinceCode } = feature.properties
  const province = Boolean(provinceCode)
  const code = province ? provinceCode : countryCode
  const geometry = feature.geometry
  if (!['Polygon', 'MultiPolygon'].includes(geometry.type)) throw new Error('Unsupported geometry')
  const polygons = geometry.type === 'Polygon' ? [geometry.coordinates] : geometry.coordinates
  const paths = []
  for (const polygon of polygons) {
    for (const ring of polygon) {
      if (ring.length < 4) continue
      const points = ring.map(([lon, lat]) => [lon + 180, 90 - lat])
      const reduced = simplify(points, province ? 0.007 : 0.075)
      const precision = province ? 3 : 2
      const rounded = reduced.map(point => point.map(n => Number(n.toFixed(precision))))
      // Small islands must not collapse to a line. Retain their original precision.
      const distinct = new Set(rounded.map(point => point.join(',')))
      const output = distinct.size >= 3 ? rounded : reduced.map(point => point.map(n => Number(n.toFixed(6))))
      if (province) for (const [x,y] of output) {
        bounds[0] = Math.min(bounds[0], x); bounds[1] = Math.min(bounds[1], y)
        bounds[2] = Math.max(bounds[2], x); bounds[3] = Math.max(bounds[3], y)
      }
      paths.push('M' + output.map(point => point.join(',')).join('L') + 'Z')
    }
  }
  if (!paths.length) throw new Error('Missing paths: ' + code)
  maps[province ? 'vietnam' : 'world'].push({ code, path: paths.join('') })
}
if (new Set(maps.vietnam.map(f => f.code)).size !== 34 || new Set(maps.world.map(f => f.code)).size < 190) throw new Error('Incomplete geography')
for (const list of Object.values(maps)) list.sort((a,b) => a.code.localeCompare(b.code))
const output = { version: doc.version, catalogVersion: doc.catalogVersion, sourceSha256: sha, vietnamViewBox: [bounds[0] - .3, bounds[1] - .3, bounds[2] - bounds[0] + .6, bounds[3] - bounds[1] + .6].map(x => Number(x.toFixed(3))).join(' '), ...maps }
const json = JSON.stringify(output) + '\n'
writeFileSync(target, json)
console.log('PASS: ' + maps.vietnam.length + ' provinces, ' + maps.world.length + ' regions; ' + Buffer.byteLength(json) + ' bytes; source ' + sha)
