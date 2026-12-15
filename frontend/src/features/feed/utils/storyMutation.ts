import type { Story } from '../types'

/** Recover a failed optimistic delete without replacing newer story updates. */
export function restoreStoryAfterFailedDelete(current: Story[], deleted: Story): Story[] {
  if (current.some(story => story.id === deleted.id)) return current
  return [...current, deleted].sort((a, b) =>
    Date.parse(b.createdAt) - Date.parse(a.createdAt) || b.id - a.id)
}
