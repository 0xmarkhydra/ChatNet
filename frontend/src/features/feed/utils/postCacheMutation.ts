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

/** Preserve references for lists that do not contain a changed post. */
export function patchPostList(posts: Post[], id: number, update: (post: Post) => Post): Post[] {
  let next = posts
  posts.forEach((post, index) => {
    if (post.id !== id) return
    const updated = update(post)
    if (updated === post) return
    if (next === posts) next = posts.slice()
    next[index] = updated
  })
  return next
}

// Patch only the fields owned by the mutation, using each cache's latest post.
export function patchPostCaches(targets: PostCacheTargets, id: number, update: (post: Post) => Post) {
  const patchList = (posts: Post[]) => patchPostList(posts, id, update)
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
