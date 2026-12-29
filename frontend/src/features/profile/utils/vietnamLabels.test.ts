import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'
import boundaries from '../assets/travel-boundaries.json'
import { vietnamLabels } from './vietnamLabels'

it('matches each catalogue province to a boundary and a distinct map label', () => {
  const catalog = readFileSync('../backend/cmd/feed/travel_catalog.go', 'utf8')
  const codes = [...catalog.matchAll(/\{"(\d{2})", "/g)].map(match => match[1]).sort()
  expect(Object.keys(vietnamLabels).sort()).toEqual(codes)
  expect(boundaries.vietnam.map(region => region.code).sort()).toEqual(codes)
  const labels = Object.values(vietnamLabels)
  expect(new Set(labels.map(pin => pin.side + pin.row)).size).toBe(codes.length)
})
