import { describe, expect, it } from 'vitest'
import { axisAngle, CLOSED, leafCount, leafPose, pageAfter, tumble, turnedLeaves } from './passportTurn'

describe('passport page turning', () => {
  it.each([[8, true], [7, false], [2, true], [1, false]] as const)('walks through the book and closes it again with %i pages (spread %s)', (pages, spread) => {
    const visited: number[] = []
    for (let turned = 0; turned < leafCount(pages, spread); turned++) {
      const page = pageAfter(turned, pages, spread)
      expect(turnedLeaves(page, pages, spread)).toBe(turned)
      visited.push(page)
    }
    expect(visited[0]).toBe(CLOSED)
    expect(new Set(visited).size).toBe(leafCount(pages, spread))
    expect(pageAfter(leafCount(pages, spread), pages, spread)).toBe(CLOSED)
  })

  it('keeps the visible page when the layout changes', () => {
    expect(pageAfter(turnedLeaves(4, 7, false), 7, false)).toBe(4)
    // Pages 3 and 4 face each other in the two-page view.
    expect(pageAfter(turnedLeaves(3, 8, true), 8, true)).toBe(3)
    expect(pageAfter(turnedLeaves(4, 8, true), 8, true)).toBe(3)
  })

  it('lies flat at both ends, never passes through the book and bends only paper', () => {
    for (let step = 0; step <= 100; step++) {
      const { spine, bend } = leafPose(step / 100, 12)
      for (const angle of [spine, spine + bend * 11]) {
        expect(angle).toBeLessThanOrEqual(0.0001)
        expect(angle).toBeGreaterThanOrEqual(-180.0001)
      }
      expect(leafPose(step / 100, 1).bend).toBe(0)
    }
    expect(leafPose(0.5, 12).spine).toBeCloseTo(-135)
  })

  it('turns the closed book towards the pointer', () => {
    const { axis, angle } = axisAngle(tumble([0, 0, 0, 1], 90, 0))
    expect(axis[1]).toBeGreaterThan(0)
    expect(angle).toBeCloseTo(180 / Math.PI)
    expect(axisAngle([0, 0, 0, 1]).angle).toBe(0)
  })
})
