import type { Post } from '../feed'

export type DiscoverPost = Post
/** Nearby responses are full Feed posts with an extra distance field. */
export type ExplorePost = Post & { distanceMeters: number }
