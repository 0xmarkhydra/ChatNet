import { expect, it } from 'vitest'
import { placeSeason, placeSuggestions, themePlaces } from './placeSuggestions'

it('puts places in season first, skips visited ones and names the next good month', () => {
  const december = placeSuggestions(new Set(['22']), 12)
  expect(december.map(place => [place.name, place.wait])).toEqual([['Đà Lạt', 0], ['An Giang', 0], ['Huế', 1]])
  expect(december[2].from).toBe(1)
  expect(placeSeason('JP', 12).wait).toBe(99)
  expect(themePlaces('sea', 12).map(place => place.code)).toEqual(['22', '91', '56'])
})
