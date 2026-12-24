import { readFileSync } from 'node:fs'
import { expect, it } from 'vitest'
import { VIETNAM_TILES } from './vietnamTiles'

it('places every catalogue province on its own tile', () => {
  const catalog = readFileSync('../backend/cmd/feed/travel_catalog.go', 'utf8')
  const codes = [...catalog.matchAll(/\{"(\d{2})", "/g)].map(match => match[1])
  expect(Object.keys(VIETNAM_TILES).sort()).toEqual(codes.sort())
  expect(new Set(Object.values(VIETNAM_TILES).map(String)).size).toBe(codes.length)
})
