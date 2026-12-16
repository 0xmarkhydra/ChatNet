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
  setItems: Dispatch<SetStateAction<T[]>>, size: number, delay = 0,
) {
  const request = useLatest(load)
  const active = useRef<AbortController | null>(null)
  const cursor = useRef(0)
  const [status, setStatus] = useState<'loading' | 'more' | 'done' | 'error'>('loading')
  const fetchPage = useCallback(async () => {
    if (active.current) return
    const controller = new AbortController()
    active.current = controller
    const before = cursor.current
    setStatus('loading')
    try {
      const response = await request.current(before, controller.signal)
      if (!response.ok) throw new Error()
      const items = await response.json() as T[]
      if (!Array.isArray(items)) throw new Error()
      if (controller.signal.aborted) return
      setItems(current => before ? [...current, ...items.filter(item => !current.some(row => row.id === item.id))] : items)
      cursor.current = items.at(-1)?.id ?? 0
      setStatus(items.length === size ? 'more' : 'done')
    } catch {
      if (!controller.signal.aborted) setStatus('error')
    } finally {
      if (active.current === controller) active.current = null
    }
  }, [request, setItems, size])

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
