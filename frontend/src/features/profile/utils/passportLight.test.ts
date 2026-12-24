import { describe, expect, it } from 'vitest'
import { lightVariables, paperShade } from './passportLight'
import { tumble, type Quaternion } from './passportTurn'

const REST: Quaternion = [0, 0, 0, 1]
const number = (value: string) => Number.parseFloat(value)

describe('passport light', () => {
  it('leaves a flat cover and a flat page unchanged', () => {
    const flat = lightVariables(REST)
    expect([flat['--front-dim'], flat['--front-lit']]).toEqual(['0.000', '0.000'])
    expect(paperShade(0)[0]).toBeCloseTo(0)
    expect(paperShade(180)[1]).toBeCloseTo(0)
  })

  it('brightens a cover turned to the lamp, darkens one turned away and moves the reflection', () => {
    const towards = lightVariables(tumble(REST, -30, 0)), away = lightVariables(tumble(REST, 60, 0))
    expect(number(towards['--front-lit'])).toBeGreaterThan(0)
    expect(number(away['--front-dim'])).toBeGreaterThan(0.3)
    const places = [away, lightVariables(REST), towards].map(side => number(side['--front-x']))
    expect(new Set(places).size).toBe(3)
  })

  it('shades the back of a lifted page more than its front', () => {
    const [front] = paperShade(60), [, back] = paperShade(120)
    expect(back).toBeGreaterThan(front)
  })
})
