import { existsSync } from 'node:fs'
import { expect, it } from 'vitest'
import { samplePhoto } from './samplePhoto'

it('matches a province, a known town, or the province part of a check-in', () => {
  expect(samplePhoto('Hà nội')?.src).toBe('/places/provinces/01.jpg')
  expect(samplePhoto('Đà Lạt')?.src).toBe('/places/provinces/68.jpg')
  expect(samplePhoto('Cơm tấm Ốc Sài Gòn, Hà Nội')?.src).toBe('/places/provinces/01.jpg')
  expect(samplePhoto('Hà Đông')).toBeUndefined()
})

it('ships every photo it points to', () => {
  for (const name of ['Hà Nội', 'Cao Bằng', 'Cà Mau', 'Hội An']) expect(existsSync('public' + samplePhoto(name)!.src)).toBe(true)
})
