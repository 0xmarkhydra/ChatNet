import { useContext, useEffect, useMemo, useRef, useState } from 'react'
import { SessionContext } from '@/shared/context/SessionContext'
import { useLatest } from '@/shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { forgetTravelCache, readTravelCache, staleTravelCache, travelCacheFresh, useTravelCacheKey, writeTravelCache } from './travelQueryCache'
import { createSessionMutationEngine } from '@/shared/lib/mutationEngine'
import type { ProfileRequest } from '../api/profile'
import { isDefinitiveTravelFailure } from '../api/travelMutation'
import { TravelRequestError } from '../api/travelPassport'
import { readTravelNotes, readTravelNote, readTravelWishes, saveTravelNote, deleteTravelNote, setTravelWish, importTravelLocal, type TravelNote } from '../api/travelPrivate'
import { createPrivateTravelJournal, readLegacyTravel, makeTravelImport, clearImportedTravel, type PrivateIntent } from '../lib/travelPrivateRecovery'

type Data = { notes: TravelNote[]; wishes: string[]; cursor: string | null }
const empty: Data = { notes: [], wishes: [], cursor: null }
export function useTravelPrivate(request: ProfileRequest, username: string, sessionKey: string) {
  const context = useContext(SessionContext)
  const accountId = context?.session.user.id ?? 0
  const identity = context?.session.sessionId === sessionKey && context?.session.user.username.toLowerCase() === username.toLowerCase()
  const current = () => !!identity && context?.sessionRef.current?.sessionId === sessionKey && context.sessionRef.current.user.id === accountId && context.sessionRef.current.user.username.toLowerCase() === username.toLowerCase()
  const transport = useLatest(request)
  const active = useRef<AbortController | null>(null)
  const cacheKey = useTravelCacheKey(username, identity ? 'private' : undefined, sessionKey)
  const [state, setState] = useState<Data>(() => readTravelCache<Data>(cacheKey) ?? empty)
  const [freshKey] = useState(() => travelCacheFresh(cacheKey) ? cacheKey : null)
  const [loading, setLoading] = useState(!freshKey)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const [conflict, setConflict] = useState(false)
  const [revision, setRevision] = useState(0)
  const [importRevision, setImportRevision] = useState(0)
  const [recovery] = useState(() => {
    if (!identity) return null
    try {
      if (!navigator.locks) throw new Error('Travel recovery lock unavailable')
      const journal = createPrivateTravelJournal(localStorage, accountId)
      return { journal, pending: journal.read() }
    } catch { return null }
  })
  const [pending, setPending] = useState<PrivateIntent | null>(recovery?.pending ?? null)
  const [legacy, setLegacy] = useState(() => {
    if (!identity) return false
    try { const v = readLegacyTravel(localStorage, username); return !!(v.notes.length || v.codes.length) }
    catch { return true }
  })
  const engine = useMemo(() => createSessionMutationEngine(), [])
  const isCurrent = useLatest(current)
  useEffect(() => {
    if (!identity) return
    if (revision === 0 && freshKey === cacheKey && travelCacheFresh(cacheKey)) return
    const controller = new AbortController()
    active.current = controller
    const guarded: ProfileRequest = (path, init) => {
      if (controller.signal.aborted || !isCurrent.current()) return Promise.reject(new Error('Travel session changed'))
      return transport.current(path, init)
    }
    void Promise.all([readTravelNotes(guarded, controller.signal), readTravelWishes(guarded, controller.signal)])
      .then(([page, wishes]) => {
        if (!controller.signal.aborted && isCurrent.current()) {
          const next = { notes: page.notes, wishes, cursor: page.nextCursor }
          setState(next); writeTravelCache(cacheKey, next); setError(false)
        }
      }).catch(error => { if (!controller.signal.aborted && isCurrent.current()) { if (error instanceof TravelRequestError && [401,403,404].includes(error.status)) { forgetTravelCache(cacheKey); setState(empty) } setError(true) } })
      .finally(() => {
        if (!controller.signal.aborted && isCurrent.current()) setLoading(false)
        if (active.current === controller) active.current = null
      })
    return () => { controller.abort(); active.current?.abort(); active.current = null }
  }, [freshKey, identity, sessionKey, accountId, revision, isCurrent, transport, cacheKey])
  function retry() {
    if (active.current || busy || !current()) return
    staleTravelCache(cacheKey); setLoading(true); setError(false); setConflict(false); setRevision(v => v + 1)
  }
  useTravelInvalidation(!!identity, loading || busy || !!pending || conflict, ['journal', 'wishes', 'private'], retry)
  async function more() {
    if (!state.cursor || active.current || !current() || busy) return
    const controller = new AbortController()
    active.current = controller
    setLoading(true); setError(false)
    try {
      const page = await readTravelNotes(request, controller.signal, state.cursor)
      if (!controller.signal.aborted && current()) setState(old => ({ ...old, notes: [...new Map([...old.notes, ...page.notes].map(n => [n.id, n])).values()], cursor: page.nextCursor }))
    } catch { if (!controller.signal.aborted && current()) setError(true) }
    finally { if (active.current === controller) active.current = null; if (!controller.signal.aborted && current()) setLoading(false) }
  }
  async function mutate(intent: PrivateIntent, verifyOnly = false): Promise<boolean> {
    if (!recovery || active.current || busy || !current() || (!verifyOnly && pending)) return false
    forgetTravelCache(cacheKey)
    if (!verifyOnly && (intent.kind === 'note' || intent.kind === 'delete') && !intent.version) return false
    const controller = new AbortController()
    const alive = () => !controller.signal.aborted && current()
    const guarded: ProfileRequest = (path, init) => alive() ? request(path, init) : Promise.reject(new Error('Travel session changed'))
    active.current = controller
    setBusy(true); setError(false); setConflict(false)
    let confirmed = false
    try {
      await recovery.journal.locked(async () => {
        if (!alive()) return
        const stored = recovery.journal.read()
        setPending(stored)
        if (verifyOnly) {
          if (!stored || JSON.stringify(stored) !== JSON.stringify(intent)) return
        } else {
          if (stored) return
          if (intent.kind === 'import') {
            const latest = readLegacyTravel(localStorage, username)
            if (latest.rawNotes !== intent.rawNotes || latest.rawWishes !== intent.rawWishes) {
              setLegacy(!!(latest.notes.length || latest.codes.length))
              throw new Error('Legacy travel data changed')
            }
          }
          recovery.journal.write(intent); setPending(intent)
        }
        try {
          await engine.runOptimistic('private-travel:' + accountId, {
            isCurrent: alive,
            preview: () => {
              if (verifyOnly || intent.kind !== 'wish') return
              setState(old => ({ ...old, wishes: intent.saved ? [...new Set([...old.wishes, intent.code])] : old.wishes.filter(v => v !== intent.code) }))
            },
            request: async () => {
              const signal = controller.signal
              if (intent.kind === 'import') {
                // Receipt-backed exact replay is safe, but only after explicit user action.
                await importTravelLocal(guarded, signal, intent)
                return null
              }
              if (verifyOnly) {
                if (intent.kind === 'wish') {
                  const codes = await readTravelWishes(guarded, signal)
                  if (codes.includes(intent.code) !== intent.saved) throw new Error('Unconfirmed travel wish')
                  return null
                }
                const note = await readTravelNote(guarded, signal, intent.id)
                if (intent.kind === 'delete' ? note !== null : note?.content !== intent.content.trim()) throw new Error('Unconfirmed travel note')
                return note
              }
              if (intent.kind === 'note' || intent.kind === 'delete') {
                if (!intent.version) throw new Error('Note version required')
                if (intent.kind === 'note') return saveTravelNote(guarded, signal, intent.id, intent.content, intent.version)
                await deleteTravelNote(guarded, signal, intent.id, intent.version)
              }
              else await setTravelWish(guarded, signal, intent.code, intent.saved)
              return null
            },
            commit: note => {
              if (intent.kind === 'import') {
                clearImportedTravel(localStorage, username, intent)
                const remaining = readLegacyTravel(localStorage, username)
                setLegacy(!!(remaining.notes.length || remaining.codes.length))
              }
              recovery.journal.write(null); setPending(null); confirmed = true
              if (intent.kind === 'note' && note) setState(old => ({ ...old, notes: old.notes.some(n => n.id === note.id) ? old.notes.map(n => n.id === note.id ? note : n) : [note, ...old.notes] }))
              if (intent.kind === 'delete') setState(old => ({ ...old, notes: old.notes.filter(n => n.id !== intent.id) }))
              if (intent.kind === 'wish') setState(old => ({ ...old, wishes: intent.saved ? [...new Set([...old.wishes, intent.code])] : old.wishes.filter(v => v !== intent.code) }))
              if (intent.kind === 'import') { setLoading(true); setRevision(v => v + 1); setImportRevision(v => v + 1) }
            },
            rollback: () => setState(state),
          })
        } catch (err) {
          if (!verifyOnly && alive() && isDefinitiveTravelFailure(err)) {
            recovery.journal.write(null); setPending(null)
            if (err instanceof TravelRequestError && err.status === 409 && (intent.kind === 'note' || intent.kind === 'delete')) setConflict(true)
          }
          throw err
        }
      })
    } catch {
      if (alive()) {
        try { setPending(recovery.journal.read()) } catch { /* Keep pending UI; do not resend. */ }
        setError(true)
      }
    } finally {
      if (active.current === controller) active.current = null
      if (alive()) setBusy(false)
    }
    return confirmed
  }
  async function importLocal() {
    if (!current() || pending || busy) return
    try {
      const batch = makeTravelImport(localStorage, username)
      if (batch) await mutate(batch)
    } catch { setError(true) }
  }
  async function discard() {
    if (!recovery || !pending || active.current || !current()) return
    try {
      await recovery.journal.locked(async () => {
        if (!current()) return
        const stored = recovery.journal.read()
        if (JSON.stringify(stored) !== JSON.stringify(pending)) { setPending(stored); return }
        // Import has a receipt: retain its stable ID until acknowledgement, never regenerate it.
        if (stored?.kind === 'import') return
        recovery.journal.write(null); setPending(null); retry()
      })
    } catch { setError(true) }
  }
  return { ...(identity ? state : empty), importRevision, loading: !!identity && loading, busy: !!identity && busy, error: !!identity && error, conflict: !!identity && conflict, pending: identity ? pending : null, legacy: !!identity && legacy, storageUnavailable: !!identity && !recovery, writable: !!identity && !!recovery && !loading && !busy && !pending && !error, retry, more, mutate, importLocal, verify: () => pending ? mutate(pending, true) : Promise.resolve(false), discard }
}
export type TravelPrivateState = ReturnType<typeof useTravelPrivate>
