import type { Dispatch, SetStateAction, ReactNode } from 'react'
import type { FriendSearchResult, FriendConnection } from '../contacts'
import type { ApiRequest } from '../../shared/types/api'
import type { useExploreCommunities } from './hooks/useExploreCommunities'

export type ExploreCommunitiesState = ReturnType<typeof useExploreCommunities>
export type DiscoverSectionProps = {
  username?: string
  onCheckIn?: (place: {id:string; name:string}) => void
  lastCheckIn?: number
  renderCommunities?: (id: number | undefined, search: string, suggestions: ReactNode) => ReactNode
  request: ApiRequest
  sessionId: string
  interpretation?: { accountId: number; initialTarget: string }
  actOnFriend: (friend: FriendSearchResult | FriendConnection, decline?: boolean) => Promise<void>
  findNearby: () => Promise<void | string>
  friendActionBusy: number | null
  friendRelationship: (userId: number) => 'accepted' | 'incoming' | 'outgoing' | 'none'
  globalSearch: string
  scopedHeaderSearch?: boolean
  nearbyBusy: boolean
  nearbyRadiusKm: number
  nearbyResultRadiusKm: number
  nearbyScanning: boolean
  nearbyUntil: number
  nearbyUsers: FriendSearchResult[]
  setGlobalSearch: Dispatch<SetStateAction<string>>
  setNearbyRadiusKm: Dispatch<SetStateAction<number>>
  stopNearby: () => Promise<void>
}
