import { useEffect, type RefObject } from 'react'
import { preloadStoryAudio, releaseVisibleStoryAudio } from '../lib/storyAudioCache'
import type { Story } from '../types'

/** Warm only cards intersecting the viewport, with a bounded fallback for older browsers. */
export function useStoryAudioPreload(stories: readonly Story[], container: RefObject<HTMLElement | null>) {
  useEffect(() => {
    const root = container.current
    if (!root) return
    const byId = new Map(stories.map(story => [String(story.id), story.music]))
    const cards = [...root.querySelectorAll<HTMLElement>('[data-story-audio-id]')]
    const musicFor = (card: HTMLElement) => byId.get(card.dataset.storyAudioId ?? '')
    const warm = (card: HTMLElement) => preloadStoryAudio(musicFor(card), 'visible')
    if (typeof IntersectionObserver === 'undefined') {
      cards.slice(0, 3).forEach(warm)
      return () => cards.slice(0, 3).forEach(card => releaseVisibleStoryAudio(musicFor(card)))
    }
    const visible = new Set<HTMLElement>()
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        const card = entry.target as HTMLElement
        if (entry.isIntersecting) visible.add(card)
        else { visible.delete(card); releaseVisibleStoryAudio(musicFor(card)) }
      }
      visible.forEach(warm)
    }, { threshold: .25 })
    cards.forEach(card => observer.observe(card))
    return () => {
      observer.disconnect()
      visible.forEach(card => releaseVisibleStoryAudio(musicFor(card)))
    }
  }, [stories, container])
}
