import { expect, it, vi } from 'vitest'
import { createCommentMutationQueue } from './commentMutationQueue'

it('serializes writes to one post but allows other posts to proceed', async () => {
  const queue = createCommentMutationQueue()
  let finish!: (value: string) => void
  const first = queue.run(1, () => new Promise<string>(resolve => { finish = resolve }))
  const next = vi.fn(async () => 'second')
  const second = queue.run(1, next)
  await expect(queue.run(2, async () => 'independent')).resolves.toBe('independent')
  expect(next).not.toHaveBeenCalled()
  finish('first')
  await expect(first).resolves.toBe('first')
  await expect(second).resolves.toBe('second')
})

it('does not replay a failed write and allows subsequent work', async () => {
  const queue = createCommentMutationQueue()
  const fail = vi.fn(async () => { throw new Error('unknown outcome') })
  const first = queue.run(1, fail)
  const second = queue.run(1, async () => 'next')
  await expect(first).rejects.toThrow('unknown outcome')
  await expect(second).resolves.toBe('next')
  expect(fail).toHaveBeenCalledTimes(1)
})
