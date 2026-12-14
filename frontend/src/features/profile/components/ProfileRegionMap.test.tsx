import { describe, it, expect } from 'vitest'
import { renderToStaticMarkup } from 'react-dom/server'
import ProfileRegionMap from './ProfileRegionMap'
import ProfilePassportSummary from './ProfilePassportSummary'
import boundaries from '../assets/travel-boundaries.json'
import type { TravelPassport } from '../api/travelPassport'

const data: TravelPassport = {
  isOwner: true, visibility: 'details', geographyStatus: 'ready', geographyVersion: boundaries.version,
  catalogVersion: boundaries.catalogVersion, provincesVisited: 1, provincesTotal: boundaries.vietnam.length,
  countriesCount: 1, tripsCount: 0, tripsThisMonth: 0, provinces: [{ code: '01', firstVisitedAt: '2026-12-01T00:00:00Z' }],
  countries: [{ code: 'VN', firstVisitedAt: '2026-12-01T00:00:00Z' }], trips: [], currentTrip: null, badges: [],
}
const catalog = { version: boundaries.catalogVersion, provincesTotal: boundaries.vietnam.length, provinces: boundaries.vietnam.map(({ code }) => ({ code, name: code })) }

describe('passport geography display', () => {
  it('contains the complete reviewed code sets with no duplicated regions', () => {
    expect(boundaries.vietnam).toHaveLength(34)
    expect(boundaries.world).toHaveLength(237)
    for (const list of [boundaries.vietnam, boundaries.world]) {
      expect(new Set(list.map(item => item.code)).size).toBe(list.length)
      expect(list.every(item => item.path.startsWith('M') && item.path.endsWith('Z'))).toBe(true)
    }
  })
  it('colors exactly the server-confirmed province', () => {
    const html = renderToStaticMarkup(<ProfileRegionMap data={data} catalog={catalog} />)
    expect(html.match(/data-visited="true"/g)).toHaveLength(1)
    expect(html).toContain('data-geography-code="01" data-visited="true"')
    expect(html.match(/data-geography-code=/g)).toHaveLength(34)
  })
  it('does not draw a map if geography versions differ or details are hidden', () => {
    for (const value of [{ ...data, geographyVersion: 'different' }, { ...data, provinces: null, countries: null }]) {
      expect(renderToStaticMarkup(<ProfileRegionMap data={value} catalog={catalog} />)).not.toContain('data-geography-code')
    }
  })
  it('keeps the overview map compact while preserving the full destination list in Places', () => {
    const overview = renderToStaticMarkup(<ProfileRegionMap data={data} catalog={catalog} layout="overview" />)
    const places = renderToStaticMarkup(<ProfileRegionMap data={data} catalog={catalog} layout="places" />)
    expect(overview).toContain('data-geography-code="01" data-visited="true"')
    expect(overview).not.toContain('<progress')
    expect(places).toContain('<progress')
    expect(places).toContain('aria-label="01"')
  })
  it('uses the server denominator for progress and hides it when absent', () => {
    const state = { data, catalog, busy: false, error: false, retry: () => {} }
    expect(renderToStaticMarkup(<ProfilePassportSummary passport={state} />)).toContain('<progress')
    expect(renderToStaticMarkup(<ProfilePassportSummary passport={{ ...state, data: { ...data, provincesTotal: null } }} />)).not.toContain('<progress')
  })
})