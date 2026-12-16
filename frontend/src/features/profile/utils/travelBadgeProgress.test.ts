import { describe, expect, it } from 'vitest'
import type { TravelPassport } from '../api/travelPassport'
import { travelBadgeProgress } from './travelBadgeProgress'

const passport: TravelPassport = { isOwner:true, visibility:'details', geographyStatus:'ready', catalogVersion:'v1', provincesVisited:3, provincesTotal:34, countriesCount:2, tripsCount:4, tripsThisMonth:1, provinces:[], countries:[], trips:[], currentTrip:null, badges:['first_checkin'] }

describe('travelBadgeProgress', () => {
  it('uses the actual backend thresholds, not V7 sample counts', () => {
    expect(travelBadgeProgress('first_checkin', passport)).toEqual({ current:1,total:1 })
    expect(travelBadgeProgress('ten_provinces', passport)).toEqual({ current:3,total:10 })
    expect(travelBadgeProgress('all_vietnam', passport)).toEqual({ current:3,total:34 })
    expect(travelBadgeProgress('three_countries', passport)).toEqual({ current:2,total:3 })
    expect(travelBadgeProgress('five_shared_trips', passport)).toEqual({ current:4,total:5 })
  })
  it('does not present unknown geography as zero progress', () => {
    expect(travelBadgeProgress('ten_provinces',{...passport, geographyStatus:'unavailable',provincesVisited:null})).toBeNull()
    expect(travelBadgeProgress('all_vietnam',{...passport, provincesTotal:null})).toBeNull()
    expect(travelBadgeProgress('summit',passport)).toBeNull()
  })
})
