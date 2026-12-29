import { describe, expect, it } from 'vitest'
import { renderToStaticMarkup } from 'react-dom/server'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import { parseTravelPassport } from '../api/travelPassport'
import { travelBadgeCodes } from '../utils/travelBadgeLevels'
import JourneyBadges from './JourneyBadges'
import { JourneyMedals } from './JourneyShowcase'

const goals = [1, 3, 7, 15, 30]
const raw = {
  isOwner: true, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'test',
  provincesVisited: 1, provincesTotal: 34, countriesCount: 1, tripsCount: 0, tripsThisMonth: 0,
  provinces: [], countries: [], trips: [], currentTrip: null, badges: ['first_checkin'],
  badgeLevels: [
    ...travelBadgeCodes.map((code) => ({ code, level: code === 'hoian' ? 3 : code === 'hue' ? 5 : 0, value: code === 'hoian' ? 9 : 0, goals })),
    { code: 'from_a_newer_server', level: 1, value: 1, goals },
  ],
}
const render = (locale: string, node: React.ReactNode) =>
  renderToStaticMarkup(<UiLocaleContext.Provider value={{ locale }}>{node}</UiLocaleContext.Provider>)

describe('leveled travel badges', () => {
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('lists every badge with its level and next goal in %s', (locale) => {
    const t = createUiTranslator(locale)
    const html = render(locale, <JourneyBadges data={parseTravelPassport(raw, true)} onAction={() => {}} />)
    for (const code of travelBadgeCodes) {
      expect(html).toContain(t(`profile.badge_${code}`))
      expect(t(`profile.badgeRule_${code}`)).not.toContain('profile.')
    }
    expect(html).toContain(t('profile.badgeGold'))
    expect(html).toContain('9 / 15')
    expect(html).toContain(t('profile.dashBadgeUnlocked', { earned: '3', total: '35' }))
    expect(html).toContain(t('profile.travelFilterAll'))
    expect(html).not.toContain('from_a_newer_server')
    expect(html).toMatch(/data-emblem="hoian" data-tier="3"/)
    expect(html).toMatch(/data-emblem="hue" data-tier="5"/)
  })
  it('features the highest levels first', () => {
    const html = render('en', <JourneyMedals data={parseTravelPassport(raw, true)} />)
    expect(html.indexOf('data-emblem="hue"')).toBeGreaterThan(-1)
    expect(html.indexOf('data-emblem="hue"')).toBeLessThan(html.indexOf('data-emblem="hoian"'))
  })
  it('keeps the original badges when an older server sends no levels', () => {
    const data = parseTravelPassport({ ...raw, badgeLevels: undefined }, true)
    expect(data.badgeLevels).toBeNull()
    expect(render('en', <JourneyBadges data={data} onAction={() => {}} />)).toContain(createUiTranslator('en')('profile.dashBadgeUnlocked', { earned: '1', total: '5' }))
  })
  it('never keeps levels for a passport that shares only counts', () => {
    expect(parseTravelPassport({ ...raw, isOwner: false, visibility: 'counts' }, false).badgeLevels).toBeNull()
  })
  it('rejects malformed levels', () => {
    expect(parseTravelPassport({ ...raw, badgeLevels: [{ code: 'hue', level: 9, value: 1, goals }] }, true).badgeLevels).toBeNull()
  })
})
