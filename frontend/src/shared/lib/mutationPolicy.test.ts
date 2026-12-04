import { describe, expect, it } from 'vitest'
import { mayReplayMutation, mutationContract } from './mutationPolicy'

describe('verified API mutation policy', () => {
  it.each([
    ['GET', '/api/posts/42', 'safe-read-retry', undefined],
    ['POST', '/api/posts/42/save', 'reconcile-only', '/api/posts/42?comments=none'],
    ['POST', '/api/posts/42/like', 'reconcile-only', '/api/posts/42?comments=none'],
    ['POST', '/api/posts/42/reactions', 'reconcile-only', '/api/posts/42?comments=none'],
    ['POST', '/api/posts/42/repost', 'reconcile-only', '/api/posts/42?comments=none'],
    ['DELETE', '/api/posts/42/repost', 'reconcile-only', '/api/posts/42?comments=none'],
    ['PATCH', '/api/posts/42', 'reconcile-only', '/api/posts/42?comments=none'],
    ['DELETE', '/api/posts/42', 'reconcile-only', '/api/posts/42?comments=none'],
    ['POST', '/api/posts', 'manual-review-required', '/api/posts?scope=mine&limit=20'],
    ['POST', '/api/posts/42/comments', 'manual-review-required', '/api/posts/42/comments?limit=10&sort=newest'],
    ['PATCH', '/api/posts/42/comments/7', 'reconcile-only', '/api/posts/42/comments?limit=10&sort=newest'],
    ['PUT', '/api/posts/42/comments/7/like', 'reconcile-only', '/api/posts/42/comments?limit=10&sort=newest'],
    ['POST', '/api/stories', 'manual-review-required', '/api/stories?includeText=true'],
    ['DELETE', '/api/stories/9', 'reconcile-only', '/api/stories?includeText=true'],
    ['PUT', '/api/stories/9/like', 'reconcile-only', '/api/stories/9/like'],
    ['POST', '/api/marketplace/orders', 'idempotent-replay', '/api/marketplace/orders'],
    ['POST', '/api/chat/messages', 'manual-review-required', undefined],
    ['POST', '/api/unknown', 'manual-review-required', undefined],
  ] as const)('%s %s => %s', (method, path, policy, reconcilePath) => {
    expect(mutationContract(method, path)).toMatchObject({ policy })
    expect(mutationContract(method, path).reconcilePath).toBe(reconcilePath)
  })

  it('never replays toggles regardless of request id and rejects unverified endpoints', () => {
    expect(mayReplayMutation('POST', '/api/posts/1/save', { sameAccount: true, sameKey: true, samePayload: true, key: 'keyABC123' })).toBe(false)
    expect(mayReplayMutation('POST', '/api/stories', { sameAccount: true, sameKey: true, samePayload: true, key: 'keyABC123' })).toBe(false)
    expect(mayReplayMutation('POST', '/api/chat/messages', { sameAccount: true, sameKey: true, samePayload: true, key: 'keyABC123' })).toBe(false)
  })

  it('checkout replay requires same buyer, identical valid idempotency key, and backend-verified path', () => {
    const data = { sameAccount: true, sameKey: true, samePayload: true, key: 'replay_key_1234' }
    expect(mayReplayMutation('POST', '/api/marketplace/orders', data)).toBe(true)
    expect(mayReplayMutation('POST', '/api/marketplace/orders', { ...data, sameAccount: false })).toBe(false)
    expect(mayReplayMutation('POST', '/api/marketplace/orders', { ...data, sameKey: false })).toBe(false)
    expect(mayReplayMutation('POST', '/api/marketplace/orders', { ...data, samePayload: false })).toBe(false)
    expect(mayReplayMutation('POST', '/api/marketplace/orders', { ...data, key: 'x' })).toBe(false)
  })
})