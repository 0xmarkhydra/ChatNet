import { describe, expect, it } from 'vitest'
import { computeCropRect } from './cropPassportImage'

describe('computeCropRect', () => {
  it('keeps the full dimensions for original preset at 1x zoom', () => {
    expect(computeCropRect(1600, 900, 'original', 1, 0, 0)).toEqual({
      sx: 0,
      sy: 0,
      sw: 1600,
      sh: 900,
      dw: 1280,
      dh: 720,
    })
  })

  it('center-crops a wide photo to square and respects pan limits', () => {
    expect(computeCropRect(1000, 500, 'square', 1, 0, 0)).toEqual({
      sx: 250,
      sy: 0,
      sw: 500,
      sh: 500,
      dw: 500,
      dh: 500,
    })
    expect(computeCropRect(1000, 500, 'square', 1, 5, -5)).toEqual({
      sx: 500,
      sy: 0,
      sw: 500,
      sh: 500,
      dw: 500,
      dh: 500,
    })
  })

  it('zooms inward without exceeding image bounds', () => {
    const rect = computeCropRect(800, 1000, 'portrait', 2, 0.5, -0.5)
    expect(rect.sw).toBe(400)
    expect(rect.sh).toBe(500)
    expect(rect.sx).toBe(300)
    expect(rect.sy).toBe(125)
  })
})
