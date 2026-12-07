import { useEffect, useRef } from 'react'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import type { AppDataContext } from '../../../shared/types/api'
import type { Story } from '../types'
import { listStories } from '../api/stories'
import { useAvatarStoryStatuses } from './useAvatarStoryStatuses'

export function useFeedStories({ session, sessionRef, apiFetch, setStatus }: AppDataContext) {
  // Reset before paint on session changes, including A → B → A. Old async setters
  // are tied to the previous visit and cannot repopulate the next account.
  const [stories, setStories] = useScopedState<Story[]>(session?.sessionId ?? null, [])
  const [storyLoadState, setStoryLoadState] = useScopedState<'loading' | 'ready' | 'error'>(session?.sessionId ?? null, 'loading')
  const refreshSequence = useRef(0)
  useAvatarStoryStatuses(session?.sessionId ?? '', stories)

  // Expire cached stories even when the network is unavailable.
  useEffect(() => {
    if (!stories.length) return
    const expiresAt = Math.min(...stories.map(story => Date.parse(story.expiresAt)).filter(Number.isFinite))
    if (!Number.isFinite(expiresAt)) return
    const timer = window.setTimeout(() => {
      setStories(current => current.filter(story => Date.parse(story.expiresAt) > Date.now()))
    }, Math.min(2_147_483_647, Math.max(0, expiresAt - Date.now())))
    return () => window.clearTimeout(timer)
  }, [stories, setStories])

  async function refreshStories() {
    const request = ++refreshSequence.current
    const sessionId = session?.sessionId
    if (!sessionId) return
    setStoryLoadState(current => current === 'error' ? 'loading' : current)
    try {
      const response = await listStories(apiFetch)
      if (!response.ok) {
        if (sessionRef.current?.sessionId === sessionId && refreshSequence.current === request) setStoryLoadState('error')
        return
      }
      const data = (await response.json()) as Story[]
      if (sessionRef.current?.sessionId === sessionId && refreshSequence.current === request) {
        setStories(data.filter(item => Date.parse(item.expiresAt) > Date.now()))
        setStoryLoadState('ready')
      }
    } catch {
      if (sessionRef.current?.sessionId === sessionId && refreshSequence.current === request) {
        setStoryLoadState('error')
        setStatus('Đang kết nối lại...')
      }
    }
  }

  return { stories, setStories, refreshStories, storyLoadState }
}