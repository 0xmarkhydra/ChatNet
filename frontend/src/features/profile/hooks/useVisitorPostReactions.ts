import { useMemo, type RefObject } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import { createSessionMutationEngine } from '../../../shared/lib/mutationEngine'
import type { Post } from '../../feed'
import { reactToVisitorPost, type ProfileRequest } from '../api/profile'

type Reaction = Pick<Post, 'liked' | 'likes' | 'myReaction' | 'reactions'>
type Pending = { desired: string }
type Options = {
  scope: string
  request: ProfileRequest
  sequence: RefObject<number>
  alive: RefObject<boolean>
  commit: (post: Post, reaction: Reaction) => void
  removeUnavailable: (id: number) => void
  feedback: (message: string, kind?: 'success' | 'error') => void
}

function reactionOf(post: Pick<Post, 'liked' | 'myReaction'>): string {
  return post.myReaction || (post.liked ? '👍' : '')
}

export function previewVisitorReaction(post: Post, desired: string): Post {
  const previous = reactionOf(post)
  if (previous === desired) return post
  const counts = new Map(post.reactions?.map(({ emoji, count }) => [emoji, count]) ?? [])
  if (previous) counts.set(previous, Math.max(0, (counts.get(previous) ?? 1) - 1))
  if (desired) counts.set(desired, (counts.get(desired) ?? 0) + 1)
  return {
    ...post,
    liked: Boolean(desired),
    myReaction: desired || undefined,
    likes: Math.max(0, (post.likes ?? 0) + Number(Boolean(desired)) - Number(Boolean(previous))),
    reactions: post.reactions ? [...counts].filter(([, count]) => count > 0).map(([emoji, count]) => ({ emoji, count })) : undefined,
  }
}

async function parseReaction(response: Response, id: number): Promise<Reaction> {
  if (!response.ok) throw new Error('Reaction response unavailable')
  const value = await response.json() as Partial<Post> | null
  if (!value || value.id !== id || typeof value.liked !== 'boolean' || !Number.isFinite(value.likes) || value.likes! < 0)
    throw new Error('Invalid reaction response')
  return { liked: value.liked, likes: value.likes!, myReaction: value.myReaction, reactions: value.reactions }
}

export function useVisitorPostReactions({ scope, request, sequence, alive, commit, removeUnavailable, feedback }: Options) {
  const t = useUiTranslation()
  const latest = useLatest({ scope, commit, removeUnavailable, feedback, t })
  const engine = useMemo(() => createSessionMutationEngine(), [])
  const [pending, setPending] = useScopedState<Record<number, Pending>>(scope, {})
  const [unconfirmed, setUnconfirmed] = useScopedState<Record<number, string>>(scope, {})
  const likePreviews = useMemo(() => Object.fromEntries(Object.entries(pending).map(([id, value]) => [id, Boolean(value.desired)])), [pending])

  async function like(post: Post, emoji = '👍') {
    const generation = sequence.current
    const isCurrent = () => alive.current && latest.current.scope === scope && sequence.current === generation
    const key = 'visitor-reaction:' + scope + ':' + post.id
    const path = '/api/posts/' + post.id + (emoji === '👍' ? '/like' : '/reactions')
    const previous = reactionOf(post)
    const desired = previous === emoji ? '' : emoji
    if (!isCurrent() || pending[post.id] || engine.isPending(key) || engine.isPending('reconcile:POST:' + path)) return
    const uncertain = unconfirmed[post.id]
    async function verify() {
      return engine.reconcile({
        method: 'POST', path, isCurrent,
        read: async readPath => {
          const response = await request(readPath, { cache: 'no-store' })
          if (response.status === 403 || response.status === 404) {
            if (isCurrent()) latest.current.removeUnavailable(post.id)
            return null
          }
          return parseReaction(response, post.id)
        },
        commit: value => {
          if (value) latest.current.commit(post, value)
        },
      })
    }
    const markPending = (target: string) => setPending(current => ({ ...current, [post.id]: { desired: target } }))
    const clearUnconfirmed = () => setUnconfirmed(current => {
      if (!(post.id in current)) return current
      const next = { ...current }; delete next[post.id]; return next
    })
    try {
      if (uncertain !== undefined) {
        // A previous ACK was lost and its GET failed. This click verifies only;
        // never replay a toggle until the server state has been established.
        markPending(previous)
        const confirmed = await verify()
        if (!isCurrent()) return
        if (confirmed) {
          clearUnconfirmed()
          latest.current.feedback(latest.current.t(reactionOf(confirmed) === uncertain ? 'feed.reactionVerified' : 'feed.reactionUnconfirmed'), reactionOf(confirmed) === uncertain ? 'success' : 'error')
        }
        return
      }
      try {
        await engine.runOptimistic(key, {
          isCurrent,
          preview: () => markPending(desired),
          request: async () => parseReaction(await reactToVisitorPost(request, post.id, emoji), post.id),
          commit: value => latest.current.commit(post, value),
          // Keep preview while checking the authoritative GET after uncertain ACK.
          rollback: () => {},
        })
      } catch {
        if (!isCurrent()) return
        const confirmed = await verify()
        if (!isCurrent()) return
        if (confirmed) {
          clearUnconfirmed()
          const matches = reactionOf(confirmed) === desired
          latest.current.feedback(latest.current.t(matches ? 'feed.reactionVerified' : 'feed.reactionUnconfirmed'), matches ? 'success' : 'error')
        }
      }
    } catch {
      if (isCurrent()) {
        setUnconfirmed(current => ({ ...current, [post.id]: uncertain ?? desired }))
        latest.current.feedback(latest.current.t('feed.reactionVerifyFailed'), 'error')
      }
    } finally {
      if (isCurrent()) setPending(current => {
        if (!(post.id in current)) return current
        const next = { ...current }; delete next[post.id]; return next
      })
    }
  }

  return {
    like, likePreviews,
    preview: (post: Post) => pending[post.id] ? previewVisitorReaction(post, pending[post.id].desired) : post,
  }
}