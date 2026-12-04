import type { Dispatch, SetStateAction } from 'react'
import type { Post } from '../types'

type PostCacheTargets = {
  setPosts: Dispatch<SetStateAction<Post[]>>
  setSavedPosts: Dispatch<SetStateAction<Post[]>>
  setProfilePosts: Dispatch<SetStateAction<Post[]>>
  followingFeed: { patchPost: (id: number, update: (post: Post) => Post) => void }
  postSearch: { patchPost: (id: number, update: (post: Post) => Post) => void }
  patchRoutedPost?: (id: number, update: (post: Post) => Post) => void
}

// Patch only the fields owned by the mutation, using each cache's latest post.
export function patchPostCaches(targets: PostCacheTargets, id: number, update: (post: Post) => Post) {
  const patchList = (posts: Post[]) => posts.map(post => post.id === id ? update(post) : post)
  targets.setPosts(patchList)
  targets.setSavedPosts(patchList)
  targets.setProfilePosts(patchList)
  targets.followingFeed.patchPost(id, update)
  targets.postSearch.patchPost(id, update)
  targets.patchRoutedPost?.(id, update)
}

export function patchPostComments(current: Post, updated: Post): Post {
  return { ...current, comments: updated.comments, commentCount: updated.commentCount ?? updated.comments.length }
}
