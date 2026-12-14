import { renderToStaticMarkup } from 'react-dom/server'
import { describe, it, expect } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { Post } from '../../feed'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import ProfileTravelPlaces from './ProfileTravelPlaces'
import TravelJournal from './TravelJournal'
import TravelPassportBanner from './TravelPassportBanner'
const t=createUiTranslator('vi')
const markup=(node:React.ReactNode)=>renderToStaticMarkup(<UiLocaleContext.Provider value={{locale:'vi'}}>{node}</UiLocaleContext.Provider>)
const props={busy:false,error:'',more:false,onRetry(){},onMore(){},onOpen(){}}
describe('travel redesign',()=>{
 it('uses actual check-in media only, not device location or untagged photos',()=>{
  const posts=[
   {id:1,content:'📍 Hội An [map:15.88,108.33]',attachments:[{kind:'image',url:'https://example.test/actual.jpg'}]},
   {id:2,content:'No check-in',attachments:[{kind:'image',url:'https://example.test/unrelated.jpg'}]},
   {id:3,content:'📍 Hà Nội',repostKind:'repost',attachments:[{kind:'image',url:'https://example.test/repost.jpg'}]}
  ] as Post[]
  const html=markup(<ProfileTravelPlaces {...props} gallery showMap={false} posts={posts}/>)
  expect(html).toContain('actual.jpg')
  expect(html).not.toContain('unrelated.jpg')
  expect(html).not.toContain('repost.jpg')
  expect(html).toContain(t('profile.travelFilterPhotos'))
 })
 it('shows genuine empty states rather than example trips or photos',()=>{
  expect(markup(<ProfileTravelPlaces {...props} gallery showMap={false} posts={[]}/>)).toContain(t('profile.travelNoMedia'))
  const state={data:null,catalog:null,busy:false,error:false,retry(){}} satisfies TravelPassportState
  expect(markup(<TravelJournal passport={state}/>)).toContain(t('profile.travelEmpty'))
  expect(markup(<TravelPassportBanner action={null}/>)).toContain(t('profile.travelJourney'))
 })
})
