import { expect, it, vi } from 'vitest'
import { createMutationCoordinator, MutationAlreadyPendingError, MutationScopeExpiredError } from './mutationCoordinator'

it('previews synchronously, commits authoritative data once, and rejects duplicate requests', async () => {
  const coordinator = createMutationCoordinator()
  let finish!: (value: number) => void
  const trace: string[] = []
  const request = vi.fn(() => new Promise<number>(resolve => { finish = resolve }))
  const plan = {
    preview: () => trace.push('preview'),
    request,
    commit: (value: number) => { trace.push(`commit:${value}`) },
    rollback: () => { trace.push('rollback') },
  }
  const pending = coordinator.run('post:12:save', plan)
  expect(trace).toEqual(['preview'])
  expect(coordinator.isPending('post:12:save')).toBe(true)
  await expect(coordinator.run('post:12:save', plan)).rejects.toBeInstanceOf(MutationAlreadyPendingError)
  expect(request).toHaveBeenCalledTimes(1)
  finish(42)
  await expect(pending).resolves.toBe(42)
  expect(trace).toEqual(['preview', 'commit:42'])
  expect(coordinator.size()).toBe(0)
})

it('rolls back a rejected request, allows retry only when explicitly requested, and isolates independent keys', async () => {
  const coordinator = createMutationCoordinator()
  const rollback = vi.fn()
  const fail = coordinator.run('post:1:save', {
    preview: vi.fn(), request: async () => { throw new Error('network') },
    commit: vi.fn(), rollback,
  })
  const other = coordinator.run('post:2:save', {
    preview: vi.fn(), request: async () => 'ok',
    commit: vi.fn(), rollback: vi.fn(),
  })
  await expect(fail).rejects.toThrow('network')
  await expect(other).resolves.toBe('ok')
  expect(rollback).toHaveBeenCalledTimes(1)
  await expect(coordinator.run('post:1:save', {
    preview: vi.fn(), request: async () => 7,
    commit: vi.fn(), rollback: vi.fn(),
  })).resolves.toBe(7)
})

it('rejects stale session responses without committing or rolling back into the new account', async () => {
  const coordinator = createMutationCoordinator()
  let current = true
  let finish!: (value: number) => void
  const commit = vi.fn()
  const rollback = vi.fn()
  const operation = coordinator.run('account:A:like', {
    isCurrent: () => current,
    preview: vi.fn(),
    request: () => new Promise<number>(resolve => { finish = resolve }),
    commit, rollback,
  })
  current = false
  finish(1)
  await expect(operation).rejects.toBeInstanceOf(MutationScopeExpiredError)
  expect(commit).not.toHaveBeenCalled()
  expect(rollback).not.toHaveBeenCalled()
  expect(coordinator.size()).toBe(0)
  await expect(coordinator.run('account:A:like', {
    isCurrent: () => false, preview: vi.fn(), request: vi.fn(), commit, rollback,
  })).rejects.toBeInstanceOf(MutationScopeExpiredError)
})
