import { renderToStaticMarkup } from 'react-dom/server'
import { expect, it } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import { JourneyContentSkeleton } from './JourneyLoading'

const markup = (node: React.ReactNode) => renderToStaticMarkup(<UiLocaleContext.Provider value={{locale:'vi'}}>{node}</UiLocaleContext.Provider>)
it.each(['overview','places','trips','collections','memories','timeline','badges','year','passport'])('provides accessible loading placeholders for %s', tab => {
  const html = markup(<JourneyContentSkeleton tab={tab}/>)
  expect(html).toContain('aria-busy="true"')
  expect(html).toContain('data-slot="skeleton"')
})
