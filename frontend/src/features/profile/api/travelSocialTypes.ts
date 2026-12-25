export type JoinStatus = 'pending' | 'accepted' | 'later'
export type JoinRequest = { tripId: string; tripTitle: string; username: string; displayName: string; mutualFriend?: string; status: JoinStatus }
/** Votes are null while results are hidden from a friend who has not voted. The draft is only sent to the owner. */
export type NextPoll = { endsAt: string; open: boolean; options: { id: string; place: string; votes: number | null }[]; myVote: string | null; draft: string | null }
/** `trips` is how many trips both people joined; `at` is where the friend is now. */
export type Companion = { username: string; trips: number; at?: string }
export type TravelSocial = { joinRequests: JoinRequest[]; join: 'none' | 'sent' | 'accepted'; poll: NextPoll | null; companions: Companion[] }
export type TravelSocialChange =
  | { path: '/join'; body: { tripId: string; sent: boolean } }
  | { path: `/join-requests/${string}`; body: { status: JoinStatus } }
  | { path: '/vote' | '/draft'; body: { option: string | null } }
  | { path: '/poll'; body: { places: string[]; days: number } | null }
