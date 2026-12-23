import { useEffect, useMemo, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import type { Post } from '../../feed'
import type { ProfileRequest } from '../api/profile'
import { isPlannedTrip, postAtDestination } from '../utils/journeyStops'
import type { TravelPassportState } from './useTravelPassport'
import { useTravelTripPages } from './useTravelTripPages'

const MAX_TRIPS = 200
const noRequest: ProfileRequest = async () => {
  throw Error('No profile session')
}

export type ProfileJourneyState = ReturnType<typeof useProfileJourney>

/** Trips shown on the profile header, plus the stop currently used to filter the timeline. */
export function useProfileJourney({ request, username, sessionKey, owner, passport, posts, enabled = true }: {
  request?: ProfileRequest; username: string; sessionKey?: string; owner: boolean
  passport: TravelPassportState; posts: Post[]; enabled?: boolean
}) {
  const { data } = passport
  const visible = enabled && data && (owner || data.visibility === 'details') ? data : null
  const pages = useTravelTripPages(request ?? noRequest, username, sessionKey ?? '', Boolean(visible && request && sessionKey))
  const [selectedId, select] = useState<string | null>(null)
  // shortcut: pages are not date ordered, so all are loaded up to MAX_TRIPS; upgrade when the API sorts by date.
  const loadMore = useLatest(pages.more)
  const pending = Boolean(pages.cursor) && !pages.busy && !pages.error && pages.trips.length < MAX_TRIPS
  useEffect(() => {
    if (pending) void loadMore.current()
  }, [pending, pages.cursor, loadMore])
  const listed = pages.trips
  const stops = useMemo(() => {
    if (!visible) return []
    const trips = [...listed, ...(visible.trips ?? []), ...(visible.currentTrip ? [visible.currentTrip] : [])].filter(trip => owner || trip.shared)
    return [...new Map(trips.map(trip => [trip.id, trip])).values()]
      .sort((a, b) => b.startDate.localeCompare(a.startDate))
      .map(trip => ({
        trip, planned: isPlannedTrip(trip), current: trip.id === visible.currentTrip?.id,
        photo: posts.filter(post => postAtDestination(post, trip.destination))
          .flatMap(post => post.attachments ?? []).find(item => item.kind === 'image' && item.url?.trim())?.url,
      }))
  }, [visible, listed, owner, posts])
  const selected = stops.find(stop => stop.trip.id === selectedId)?.trip ?? null
  return {
    // The passport only counts shared trips, so owners get the number actually listed once it is complete.
    tripCount: owner && listed.length > 0 && !pages.cursor ? stops.length : visible?.tripsCount,
    stops, selected, select, currentTrip: visible?.currentTrip ?? null,
    keep: selected ? (post: Post) => postAtDestination(post, selected.destination) : undefined,
  }
}
