import { useEffect, useRef, useState } from 'react'
import { TravelRequestError } from '@/shared/api/travelCollections'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'
import type { ProfileRequest } from '../api/profile'
import { readTravelSocial, writeTravelSocial } from '../api/travelSocial'
import type { TravelSocial, TravelSocialChange } from '../api/travelSocialTypes'
import { useTravelInvalidation } from './useTravelInvalidation'

type State = { data: TravelSocial | null; busy: boolean; /** Path of the write that failed. */ failed: string | null; loadFailed: boolean }
const empty: State = { data: null, busy: false, failed: null, loadFailed: false }

export type TravelSocialState = Pick<ReturnType<typeof useTravelSocial>, 'data' | 'busy' | 'failed' | 'loadFailed' | 'change' | 'retry'>

/** Join requests, the "where next" poll and shared trips for a profile. A null username is the owner. */
export function useTravelSocial({ request, username, sessionKey, friends = '', enabled = true }: {
  request?: ProfileRequest; username: string | null; sessionKey?: string; friends?: string; enabled?: boolean
}) {
  const scope = enabled && request && sessionKey ? JSON.stringify([sessionKey, username]) : null
  const [state, setState] = useScopedState(scope, empty)
  const [revision, setRevision] = useState(0)
  const transport = useLatest(request)
  const current = useLatest({ scope, friends })
  const writing = useRef<string | null>(null)
  const writes = useRef(0)
  useEffect(() => {
    const send = transport.current
    if (!scope || !send) return
    const controller = new AbortController()
    const started = writes.current
    readTravelSocial(send, username, friends, controller.signal).then(data => {
      // A write that began after this read already returned newer data.
      if (!controller.signal.aborted && writes.current === started) setState(old => ({ ...old, data, loadFailed: false }))
    }).catch(error => {
      if (controller.signal.aborted) return
      // 404 means the profile is unavailable or the server does not have this feature yet.
      const missing = error instanceof TravelRequestError && error.status === 404
      setState(old => ({ ...old, data: missing ? null : old.data, loadFailed: !missing }))
    })
    return () => controller.abort()
  }, [scope, username, friends, revision, transport, setState])
  const retry = () => setRevision(value => value + 1)
  useTravelInvalidation(Boolean(scope), state.busy, ['resources', 'trips'], retry)

  /** Resolves to whether the server accepted the change. */
  async function change(next: TravelSocialChange) {
    const send = transport.current
    if (!scope || !send || writing.current === scope) return false
    writing.current = scope
    writes.current++
    setState(old => ({ ...old, busy: true, failed: null }))
    try {
      const data = await writeTravelSocial(send, username, friends, next)
      setState({ ...empty, data })
      return true
    } catch {
      setState(old => ({ ...old, busy: false, failed: next.path }))
      // The change may be stale or half known (closed poll, lost response), so show the server's state again.
      retry()
      return false
    } finally {
      if (writing.current === scope) writing.current = null
      // Reads of another scope are unaffected; one for new friends may have been skipped above.
      if (current.current.scope === scope) {
        writes.current++
        if (current.current.friends !== friends) retry()
      }
    }
  }
  return { ...state, change, retry }
}
