import { useEffect } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ProfileRequest } from '../api/profile'
import { readVisitedPlaces, type Visit } from '../api/visitedPlaces'

type Page = {items: Visit[]; cursor: number | null; status: 'loading' | 'ready' | 'error'}
const empty: Page = {items: [], cursor: null, status: 'loading'}

// The owner page remounts on account change. History and search are independent
// of the loaded cards, so closing them restores the previous page.
export function useVisitedPlaces(request: ProfileRequest, at?: number, term: string | null = '') {
  const api = useLatest(request)
  const scope = JSON.stringify([at,term])
  const [state, setState] = useScopedState(scope, empty)
  const [page, setPage] = useScopedState<{before?: number}>(scope, {})
  useEffect(() => {
    if (term === null) return
    const controller = new AbortController()
    const {signal} = controller
    function load() {
      void readVisitedPlaces(api.current, signal, at, page.before, term ?? '').then(data => {
        if (signal.aborted) return
        setState(old => ({
          items: page.before ? [...old.items,...data.items] : data.items,
          cursor: data.nextCursor, status: 'ready',
        }))
      }).catch(() => {
        if (!signal.aborted) setState(old => ({...old,status:'error'}))
      })
    }
    const timer = term && !page.before ? window.setTimeout(load,300) : undefined
    if (timer === undefined) load()
    return () => { clearTimeout(timer); controller.abort() }
  }, [api, at, page, setState, term])
  function next() {
    setState(old => ({...old,status:'loading'}))
    setPage({before: state.cursor ?? undefined})
  }
  return {...state, next, more: state.cursor !== null}
}
