// Full comment snapshots must be applied in write order within each post.
export function createCommentMutationQueue() {
  const tails = new Map<number, Promise<unknown>>()
  function run<T>(postId: number, work: () => Promise<T>): Promise<T> {
    const previous = tails.get(postId) ?? Promise.resolve()
    const operation = previous.catch(() => undefined).then(work)
    tails.set(postId, operation)
    const release = () => {
      if (tails.get(postId) === operation) tails.delete(postId)
    }
    void operation.then(release, release)
    return operation
  }
  return { run }
}
