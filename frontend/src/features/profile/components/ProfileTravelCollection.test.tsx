import { describe, expect, it } from 'vitest'
import { renderToStaticMarkup } from 'react-dom/server'
import { createUiTranslator, formatUiNumber, UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import type { TravelPassport } from '../api/travelPassport'
import ProfileTravelCollection from './ProfileTravelCollection'

const data: TravelPassport = {
  isOwner: true, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'test',
  provincesVisited: 1, provincesTotal: 34, countriesCount: 1, tripsCount: 1, tripsThisMonth: 1,
  provinces: [], countries: [], currentTrip: null, badges: ['first_checkin', 'unknown_badge'],
  trips: [{ id: '1', title: '京都の旅', destination: '京都市', startDate: '2026-12-01', endDate: '2026-12-03', current: false, shared: true, lookingForCompanion: false }],
}
const state: TravelPassportState = { data, catalog: null, busy: false, error: false, retry() {} }

function markup(locale: string, kind: 'badges' | 'trips', passport = state) {
  return renderToStaticMarkup(<UiLocaleContext.Provider value={{ locale }}><ProfileTravelCollection kind={kind} passport={passport} /></UiLocaleContext.Provider>)
}

describe('travel collection presentation', () => {
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('renders real trip fields and translated states in %s', locale => {
    const t = createUiTranslator(locale)
    const badges = markup(locale, 'badges')
    expect(badges).toContain(t('profile.badgeFirstCheckin'))
    expect(badges).not.toContain('unknown_badge')
    expect(badges.match(/<li /g)).toHaveLength(1)
    const trips = markup(locale, 'trips')
    expect(trips).toContain('京都の旅')
    expect(trips).toContain('京都市')
    expect(trips).toContain(formatUiNumber(3, locale, { style: 'unit', unit: 'day', unitDisplay: 'short' }))
    expect(markup(locale, 'badges', { ...state, data: { ...data, badges: [] } })).toContain(t('profile.badgesEmpty'))
    expect(markup(locale, 'trips', { ...state, data: { ...data, trips: null } })).toContain(t('profile.tripsUnavailable'))
    expect(markup(locale, 'trips', { ...state, data: null, error: true })).toContain(t('common.retry'))
    expect(markup(locale, 'trips', { ...state, data: null, busy: true })).toContain('aria-busy="true"')
  })
  it('uses only decorative local artwork and does not fabricate badges or duration for an invalid date', () => {
    const trips = data.trips!.map(trip => ({ ...trip, endDate: 'invalid' }))
    const html = markup('en', 'trips', { ...state, data: { ...data, trips } })
    const images = html.match(/<img\b[^>]*>/g) ?? []
    expect(images).toHaveLength(1)
    expect(images[0]).toMatch(/src="[^"\s]*travel-art-japan\.webp"/)
    expect(images[0]).toContain('alt=""')
    expect(images[0]).toContain('aria-hidden="true"')
    expect(html).not.toMatch(/\b\d+\s+days?\b/)
    const unknown = markup('en', 'trips', { ...state, data: { ...data, trips: trips.map(trip => ({ ...trip, destination: 'Unknown destination' })) } })
    expect(unknown).not.toContain('<img')
    expect(html).not.toContain('NaN')
    expect(markup('en', 'badges', { ...state, data: { ...data, badges: ['unknown_badge'] } })).toContain(createUiTranslator('en')('profile.badgesEmpty'))
  })
})