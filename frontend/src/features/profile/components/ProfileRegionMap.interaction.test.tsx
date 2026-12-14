// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it } from 'vitest'
import { createUiTranslator, UiLocaleContext } from '@/shared/i18n/locale'
import type { TravelPassport, TravelCatalog } from '../api/travelPassport'
import boundaries from '../assets/travel-boundaries.json'
import ProfileRegionMap from './ProfileRegionMap'

const data: TravelPassport = {
  isOwner: true, visibility: 'details', geographyStatus: 'ready',
  geographyVersion: boundaries.version, catalogVersion: boundaries.catalogVersion,
  provincesVisited: 1, provincesTotal: 34, countriesCount: 1,
  tripsCount: 0, tripsThisMonth: 0, currentTrip: null, badges: [], trips: [],
  provinces: [{ code: '01', firstVisitedAt: '2026-12-01T00:00:00Z' }],
  countries: [{ code: 'VN', firstVisitedAt: '2026-12-01T00:00:00Z' }],
}
const catalog: TravelCatalog = {
  version: boundaries.catalogVersion, provincesTotal: 34, provinces: [{ code: '01', name: 'Hà Nội' }],
}
const findButton = (container: ParentNode, label: string) =>
  Array.from(container.querySelectorAll<HTMLButtonElement>('button')).find(button => button.textContent === label || button.getAttribute('aria-label') === label)
const buttonByLabel = (container: ParentNode, label: string) =>
  Array.from(container.querySelectorAll<HTMLButtonElement>('button')).find(button => button.getAttribute('aria-label') === label)

describe('travel region map expanded interaction', () => {
  it('preserves the selected visit in the expanded map, supports locale changes and closes with Escape', async () => {
    const env = globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }
    const previous = env.IS_REACT_ACT_ENVIRONMENT
    env.IS_REACT_ACT_ENVIRONMENT = true
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const render = async (locale: string, value = data) => {
      await act(async () => root.render(<UiLocaleContext.Provider value={{ locale }}><ProfileRegionMap data={value} catalog={catalog} /></UiLocaleContext.Provider>))
    }
    try {
      const t = createUiTranslator('en')
      await render('en')
      const province = findButton(host, 'Hà Nội')
      expect(province).toBeDefined()
      await act(async () => province?.click())
      expect(province?.getAttribute('aria-pressed')).toBe('true')
      const open = buttonByLabel(host, t('common.ui.previewNamed', { v1: t('profile.footprint') }))
      expect(open).toBeDefined()
      await act(async () => open?.click())
      const dialog = () => document.body.querySelector<HTMLElement>('[role="dialog"]')
      expect(dialog()).not.toBeNull()
      expect(findButton(dialog()!, 'Hà Nội')?.getAttribute('aria-pressed')).toBe('true')
      for (const locale of ['vi', 'zh', 'ja', 'ko', 'en']) {
        await render(locale)
        const translated = createUiTranslator(locale)
        expect(dialog()?.textContent).toContain(translated('profile.footprint'))
        expect(findButton(dialog()!, 'Hà Nội')?.getAttribute('aria-pressed')).toBe('true')
      }
      const world = findButton(dialog()!, t('profile.travelMapWorld'))
      expect(world).toBeDefined()
      await act(async () => world?.click())
      expect(dialog()?.querySelectorAll('[data-geography-code]')).toHaveLength(boundaries.world.length)
      expect(dialog()?.querySelectorAll('[data-visited="true"]')).toHaveLength(1)
      await act(async () => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })))
      expect(dialog()).toBeNull()
      expect(findButton(host, t('profile.travelMapWorld'))?.getAttribute('aria-pressed')).toBe('true')
      await act(async () => open?.click())
      expect(dialog()).not.toBeNull()
      expect(dialog()?.textContent).toContain(t('profile.travelMapApproximate'))
      expect(dialog()?.querySelectorAll('a[href]')).toHaveLength(2)
      await render('en', { ...data, geographyStatus: 'hidden', visibility: 'counts', isOwner: false, provinces: null, countries: null })
      expect(dialog()).toBeNull()
      expect(document.body.querySelector('[data-geography-code]')).toBeNull()
      expect(document.body.querySelector('[data-visited="true"]')).toBeNull()
      expect(host.querySelector('[data-geography-code]')).toBeNull()
      expect(buttonByLabel(host, t('common.ui.previewNamed', { v1: t('profile.footprint') }))).toBeUndefined()
    } finally {
      await act(async () => root.unmount())
      host.remove()
      env.IS_REACT_ACT_ENVIRONMENT = previous
    }
  })
})