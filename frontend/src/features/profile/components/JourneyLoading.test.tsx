import { renderToStaticMarkup } from 'react-dom/server'
import { expect, it } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { JourneyContentSkeleton, JourneyProgress } from './JourneyLoading'
import type { TravelPassport } from '../api/travelPassport'

const markup = (node: React.ReactNode) => renderToStaticMarkup(<UiLocaleContext.Provider value={{locale:'vi'}}>{node}</UiLocaleContext.Provider>)
it('uses real counts for the segmented progress and does not invent values while loading', () => {
  const data = { provincesVisited: 1, provincesTotal: 34, countriesCount: 1 } as TravelPassport
  const html = markup(<JourneyProgress data={data}/>)
  expect(html).toContain('role="progressbar"')
  expect(html).toContain('aria-valuenow="1"')
  expect(html).toContain('aria-valuemax="34"')
  expect(html.match(/min-w-0 flex-1 rounded-sm/g)).toHaveLength(34)
  expect(markup(<JourneyProgress data={null} loading/>)).not.toContain('role="progressbar"')
  expect(markup(<JourneyProgress data={null} loading/>)).toContain('data-slot="skeleton"')
})
it.each(['overview','places','trips','collections','memories','timeline','badges','year','passport'])('provides accessible loading placeholders for %s', tab => {
  const html = markup(<JourneyContentSkeleton tab={tab}/>)
  expect(html).toContain('aria-busy="true"')
  expect(html).toContain('data-slot="skeleton"')
})
