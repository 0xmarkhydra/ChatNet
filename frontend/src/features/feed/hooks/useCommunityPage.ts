import { useCallback, useEffect, useRef, useState, type Dispatch, type SetStateAction } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import type { CommunityMetadata } from '../../chat'

export type Board = CommunityMetadata & {
  role?: 'member' | 'admin' | 'owner'
  canEdit?: boolean
  pending?: boolean
  avatarUrl?: string
}

// Each mounted list owns a single search or sort order, including its cursor.
export function useCommunityPage<T extends { id: number }>(
  load: (before: number, signal: AbortSignal) => Promise<Response>,
  setItems: Dispatch<SetStateAction<T[]>>, size: number, delay = 0, direction: 'asc' | 'desc' = 'desc',
) {
  const request = useLatest(load)
  const active = useRef<AbortController | null>(null)
  const cursor = useRef<number | null>(0)
  const [status, setStatus] = useState<'loading' | 'more' | 'done' | 'error'>('loading')
  const fetchPage = useCallback(async () => {
    const before = cursor.current
    if (active.current || before === null) return
    const controller = new AbortController()
    active.current = controller
    setStatus('loading')
    try {
      const response = await request.current(before, controller.signal)
      if (!response.ok) throw new Error()
      const items = await response.json() as T[]
      if (!Array.isArray(items) || items.some(item => !Number.isSafeInteger(item?.id) || item.id <= 0)) throw new Error()
      if (controller.signal.aborted) return
      setItems(current => {
        const accepted = before ? current : []
        const ids = new Set(accepted.map(item => item.id))
        return [...accepted, ...items.filter(item => {
          if (ids.has(item.id)) return false
          ids.add(item.id)
          return true
        })]
      })
      // Follow the raw server tail even when all rows were already present.
      const next = items.at(-1)?.id
      cursor.current = items.length === size && next !== undefined &&
        (before === 0 || (direction === 'asc' ? next > before : next < before)) ? next : null
      setStatus(cursor.current === null ? 'done' : 'more')
    } catch {
      if (!controller.signal.aborted) setStatus('error')
    } finally {
      if (active.current === controller) active.current = null
    }
  }, [request, setItems, size, direction])

  useEffect(() => {
    const timer = window.setTimeout(() => void fetchPage(), delay)
    return () => {
      window.clearTimeout(timer)
      active.current?.abort()
      active.current = null
    }
  }, [fetchPage, delay])
  return { status, fetchPage }
}
