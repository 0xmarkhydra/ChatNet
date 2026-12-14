/** Keep optimistic feed and profile like counts consistent until the server confirms a mutation. */
export function applyPostLikePreview<T extends { liked: boolean; likes: number }>(post: T, preview: boolean | undefined): T {
  if (preview === undefined) return post;
  const likes = Math.max(0, post.likes + (preview === post.liked ? 0 : preview ? 1 : -1));
  return preview === post.liked && likes === post.likes ? post : { ...post, liked: preview, likes };
}

export function applyPostLikePreviews<T extends { id: number; liked: boolean; likes: number }>(
  posts: T[],
  likePreviews: Record<number, boolean>,
): T[] {
  let projected = posts;
  for (let index = 0; index < posts.length; index++) {
    const post = posts[index];
    const next = applyPostLikePreview(post, likePreviews[post.id]);
    if (next === post) continue;
    if (projected === posts) projected = posts.slice();
    projected[index] = next;
  }
  return projected;
}
