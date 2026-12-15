import { useContext, useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { Settings2, Plus, Pencil, Trash2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import { readTravelTrips, TravelRequestError, type TravelTrip, type TravelVisibility } from '../api/travelPassport'
import { executeTravelMutation, verifyTravelMutation, type TravelMutation, type TravelMutationResult } from '../api/travelMutation'
import { createTravelRecovery, type TravelRecovery } from '../utils/travelRecovery'
import { announceTravelChange, subscribeTravelRefresh } from '../utils/travelRefresh'
import { useTravelOnline } from '../hooks/useTravelOnline'
import { SessionContext } from '@/shared/context/SessionContext'
import { createSessionMutationEngine } from '@/shared/lib/mutationEngine'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const field = 'grid min-w-0 gap-1 text-sm font-semibold'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground focus-visible:outline-2 focus-visible:outline-ring'
const options = ['private', 'counts', 'details'] as const
const visibilityKeys = { private: 'profile.passportPrivate', counts: 'profile.passportCounts', details: 'profile.passportDetails' } as const

function TravelManagerBody({ request, username, accountId, isCurrent, initialVisibility, onChanged, onBusy }: {
  request: ProfileRequest; username: string; accountId?: number; isCurrent: () => boolean; initialVisibility: TravelVisibility; onChanged: () => void; onBusy: (busy: boolean) => void
}) {
  const t = useUiTranslation()
  const online = useTravelOnline()
  const [visibility, setVisibility] = useState(initialVisibility)
  const [savedVisibility, setSavedVisibility] = useState(initialVisibility)
  const [trips, setTrips] = useState<TravelTrip[]>([])
  const [cursor, setCursor] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [listError, setListError] = useState(false)
  const [error, setError] = useState<'conflict' | 'failed' | null>(null)
  const [recovery] = useState(() => {
    if (!accountId) return { journal: null, value: { draft: null, pending: null } as TravelRecovery, failed: false }
    try {
      const journal = createTravelRecovery(window.localStorage, accountId)
      return { journal, value: journal.read(), failed: false }
    } catch { return { journal: null, value: { draft: null, pending: null } as TravelRecovery, failed: true } }
  })
  const [draft, setDraftState] = useState<TravelTrip | null>(recovery.value.draft)
  const [pending, setPending] = useState<TravelMutation | null>(recovery.value.pending)
  const [storageFailed, setStorageFailed] = useState(recovery.failed)
  function persist(nextDraft: TravelTrip | null, nextPending: TravelMutation | null) {
    if (!isCurrent()) return false
    try {
      if (accountId && !recovery.journal) throw new Error('Recovery unavailable')
      recovery.journal?.write({ draft: nextDraft, pending: nextPending })
      setStorageFailed(false)
      setDraftState(nextDraft); setPending(nextPending)
      return true
    } catch {
      setStorageFailed(true)
      return false
    }
  }
  function setDraft(next: TravelTrip | null) {
    if (!persist(next, pending) && isCurrent()) setDraftState(next)
  }
  const [confirmId, setConfirmId] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [revision, setRevision] = useState(0)
  const engine = useMemo(() => createSessionMutationEngine(), [])
  const operation = useRef<AbortController | null>(null)
  const list = useRef<AbortController | null>(null)
  const transport = useRef(request)
  useEffect(() => { transport.current = request }, [request])
  useEffect(() => {
    const controller = new AbortController()
    list.current?.abort()
    list.current = controller
    void readTravelTrips(transport.current, username, controller.signal).then(page => {
      if (controller.signal.aborted) return
      setTrips(page.trips); setCursor(page.nextCursor); setListError(false)
    }).catch(() => { if (!controller.signal.aborted) setListError(true) })
      .finally(() => { if (!controller.signal.aborted) { setLoading(false); list.current = null } })
    return () => controller.abort()
  }, [username, revision])
  useEffect(() => () => { operation.current?.abort(); list.current?.abort() }, [])
  useEffect(() => subscribeTravelRefresh(username, () => {
    if (!operation.current) { setLoading(true); setRevision(value => value + 1) }
  }), [username])

  function reload() { setLoading(true); setListError(false); setRevision(value => value + 1) }
  async function loadMore() {
    if (!cursor || list.current || operation.current) return
    const controller = new AbortController()
    list.current = controller
    setLoading(true); setListError(false)
    try {
      const page = await readTravelTrips(request, username, controller.signal, cursor)
      if (controller.signal.aborted) return
      setTrips(previous => Array.from(new Map([...previous, ...page.trips].map(item => [item.id, item])).values()))
      setCursor(page.nextCursor === cursor ? null : page.nextCursor)
    } catch { if (!controller.signal.aborted) setListError(true) }
    finally { if (!controller.signal.aborted) { list.current = null; setLoading(false) } }
  }
  function applyConfirmed(result: TravelMutationResult) {
    if (!persist(result.kind === 'save' ? null : draft, null)) throw new Error('Recovery acknowledgement unavailable')
    if (result.kind === 'save') {
      setTrips(previous => [result.trip, ...previous.filter(item => item.id !== result.trip.id)])
    } else if (result.kind === 'delete') {
      setTrips(previous => previous.filter(item => item.id !== result.id))
      setConfirmId(null)
    } else {
      setVisibility(result.visibility)
      setSavedVisibility(result.visibility)
    }
    if (accountId) announceTravelChange(username)
    onChanged(); reload()
  }
  async function mutate(intent: TravelMutation, verifyOnly = false) {
    if (!online || navigator.onLine === false || operation.current || list.current || !isCurrent() || (!verifyOnly && (pending || listError))) return
    if (!verifyOnly && !persist(draft, intent)) return
    const controller = new AbortController()
    operation.current = controller
    try {
      await engine.runOptimistic('travel:' + username, {
        isCurrent: () => !controller.signal.aborted && isCurrent(),
        preview: () => { setBusy(true); onBusy(true); setError(null) },
        request: async () => {
          if (verifyOnly) {
            const result = await verifyTravelMutation(request, username, intent, controller.signal)
            if (!result) throw new Error('Travel mutation is unconfirmed')
            return result
          }
          return executeTravelMutation(request, username, intent, controller.signal)
        },
        commit: applyConfirmed,
        // Keep the draft, UUID and confirmation on failure. Never announce success
        // or change privacy until a canonical ACK or authoritative read confirms it.
        rollback: err => setError(err instanceof TravelRequestError && err.status === 409 ? 'conflict' : 'failed'),
      })
    } catch (err) {
      if (!controller.signal.aborted && isCurrent()) {
        if (!verifyOnly && err instanceof TravelRequestError && err.status >= 400 && err.status < 500 && err.status !== 408) persist(draft, null)
        setError(err instanceof TravelRequestError && err.status === 409 ? 'conflict' : 'failed')
      }
    } finally {
      if (!controller.signal.aborted) { operation.current = null; setBusy(false); onBusy(false) }
    }
  }
  function createTrip() {
    setError(null); setConfirmId(null)
    setDraft({ id: crypto.randomUUID(), title: '', destination: '', startDate: '', endDate: '', shared: false, current: false, lookingForCompanion: false })
  }
  function submit(event: FormEvent) {
    event.preventDefault()
    if (!draft || !draft.title.trim() || !draft.destination.trim() || !draft.startDate || !draft.endDate || draft.endDate < draft.startDate || (draft.lookingForCompanion && !draft.current)) return
    const value = { ...draft, title: draft.title.trim(), destination: draft.destination.trim() }
    void mutate({ kind: 'save', trip: value })
  }
  const draftDisabled = busy || loading || Boolean(pending) || storageFailed
  const disabled = draftDisabled || !online || listError
  return <div className="grid min-w-0 gap-4">
    {!online && <p role="status" className="m-0 text-sm text-muted-foreground">{t('common.offline')}</p>}
    {storageFailed && <p role="alert" className="m-0 text-sm text-danger">{t('common.mutationRecovery.storageUnavailable')}</p>}
    {pending && <section className="grid gap-2 rounded-ui-lg border border-border p-3">
      <strong>{t('common.mutationRecovery.unconfirmed')}</strong>
      <p className="m-0 text-sm text-muted-foreground">{t('profile.travelRecoveryHint')}</p>
      <div className="flex flex-wrap gap-2">
        <Button variant="outline" disabled={busy || loading || storageFailed || !online} onClick={() => void mutate(pending, true)}>{t('profile.travelRecoveryVerify')}</Button>
        <Button variant="outline" disabled={busy || loading || storageFailed} onClick={() => {
          if (persist(pending.kind === 'save' ? null : draft, null)) { setConfirmId(null); setError(null); reload(); onChanged() }
        }}>{t('profile.travelRecoveryDiscard')}</Button>
      </div>
    </section>}
    <form className="grid gap-2 rounded-ui-lg border border-border p-3" onSubmit={event => {
      event.preventDefault()
      void mutate({ kind: 'visibility', visibility })
    }}>
      <label className={field}>{t('profile.passportVisibility')}
        <select className={input} value={visibility} disabled={busy || Boolean(pending)} onChange={event => setVisibility(event.target.value as TravelVisibility)}>
          {options.map(option => <option key={option} value={option}>{t(visibilityKeys[option])}</option>)}
        </select>
      </label>
      <Button type="submit" disabled={disabled || visibility === savedVisibility}>{t('common.saveChanges')}</Button>
    </form>
    {error && <p role="alert" className="m-0 text-sm text-danger">{t(error === 'conflict' ? 'profile.tripConflict' : 'profile.tripWriteFailed')}</p>}
    <div className="flex flex-wrap items-center justify-between gap-2">
      <h3 className="m-0 font-bold">{t('profile.manageTrips')}</h3>
      <Button variant="outline" disabled={draftDisabled || !!draft} onClick={createTrip}><Plus size={16} aria-hidden="true" />{t('profile.addTrip')}</Button>
    </div>
    {draft && <form onSubmit={submit} className="grid gap-3 rounded-ui-lg border border-border p-3">
      <label className={field}>{t('profile.tripTitle')}<input className={input} value={draft.title} required maxLength={120} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, title: event.target.value })} /></label>
      <label className={field}>{t('profile.tripDestination')}<input className={input} value={draft.destination} required maxLength={160} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, destination: event.target.value })} /></label>
      <label className={field}>{t('profile.tripStart')}<input type="date" className={input} required min="1900-01-01" max="2100-12-31" value={draft.startDate} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, startDate: event.target.value })} /></label>
      <label className={field}>{t('profile.tripEnd')}<input type="date" className={input} required min={draft.startDate || "1900-01-01"} max="2100-12-31" value={draft.endDate} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, endDate: event.target.value })} /></label>
      {(['shared', 'current', 'lookingForCompanion'] as const).map(key => <label key={key} className="flex min-h-control-touch items-center gap-2 text-sm">
        <input type="checkbox" className="size-5 accent-primary" checked={draft[key]} disabled={busy || Boolean(pending) || (key === "lookingForCompanion" && !draft.current)} onChange={event => setDraft({ ...draft, [key]: event.target.checked, ...(key === "current" && !event.target.checked ? { lookingForCompanion: false } : {}) })} />
        {t(key === 'shared' ? 'profile.tripShared' : key === 'current' ? 'profile.travelCurrentTrip' : 'profile.travelCompanion')}
      </label>)}
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={busy || Boolean(pending)} onClick={() => { setDraft(null); setError(null) }}>{t('common.cancel')}</Button><Button type="submit" disabled={disabled}>{t('common.save')}</Button></div>
    </form>}
    {loading && <p role="status" aria-busy="true">{t('common.loading')}</p>}
    {listError && <div role="alert"><p>{t('profile.tripsUnavailable')}</p><Button variant="outline" disabled={busy} onClick={reload}>{t('common.retry')}</Button></div>}
    {!loading && !listError && trips.length === 0 && <p>{t('profile.noTrips')}</p>}
    <ul className="m-0 grid list-none gap-2 p-0">
      {trips.map(item => <li key={item.id} className="grid min-w-0 gap-2 rounded-ui-md border border-border p-3">
        <div className="min-w-0 wrap-anywhere"><strong>{item.title}</strong><p className="m-0 text-sm">{item.destination}</p><p className="m-0 text-xs text-muted-foreground">{item.shared ? t('profile.tripShared') : t('profile.passportPrivate')}</p></div>
        {confirmId === item.id ? <div className="grid gap-2"><p className="m-0 text-sm">{t('profile.tripDeleteConfirm')}</p><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={busy} onClick={() => setConfirmId(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={disabled} onClick={() => void mutate({ kind: 'delete', id: item.id })}>{t('common.confirm')}</Button></div></div> :
          <div className="flex flex-wrap gap-2"><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setDraft(item); setError(null) }}><Pencil size={16} aria-hidden="true" />{t('common.edit')}</Button><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setConfirmId(item.id); setError(null) }}><Trash2 size={16} aria-hidden="true" />{t('profile.deleteTrip')}</Button></div>}
      </li>)}
    </ul>
    {cursor && !listError && <Button variant="outline" disabled={disabled} onClick={() => void loadMore()}>{t('profile.loadMoreTrips')}</Button>}
    {busy && <p role="status">{t('common.saving')}</p>}
  </div>
}

export default function ProfileTravelManager({ request, username, sessionKey, passport }: { request?: ProfileRequest; username: string; sessionKey?: string; passport: TravelPassportState }) {
  const t = useUiTranslation()
  const sessionContext = useContext(SessionContext)
  const accountId = sessionContext?.session.sessionId === sessionKey && sessionContext?.session.user.username === username ? sessionContext.session.user.id : undefined
  const isCurrent = () => {
    if (!accountId) return true
    const current = sessionContext?.sessionRef.current
    return !!current && current.sessionId === sessionKey && current.user.id === accountId
  }
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const [initialVisibility, setInitialVisibility] = useState<TravelVisibility>('counts')
  if (!request) return null
  return <Dialog open={open} onOpenChange={next => {
    if (busy) return
    if (next && !passport.data?.isOwner) return
    if (next && passport.data) setInitialVisibility(passport.data.visibility)
    setOpen(next)
  }}>
    <DialogTrigger asChild><Button variant="outline" className="min-h-control-touch rounded-full border-primary/25 bg-card px-4 text-primary hover:bg-accent cursor-pointer disabled:cursor-default" disabled={!passport.data?.isOwner}><Settings2 size={18} aria-hidden="true" />{t('profile.managePassport')}</Button></DialogTrigger>
    <DialogContent showCloseButton={!busy}>
      <DialogTitle>{t('profile.managePassport')}</DialogTitle>
      <DialogDescription>{t('profile.managePassportHint')}</DialogDescription>
      {open && <TravelManagerBody key={sessionKey + ':' + username} request={request} username={username} accountId={accountId} isCurrent={isCurrent} initialVisibility={initialVisibility} onChanged={passport.retry} onBusy={setBusy} />}
    </DialogContent>
  </Dialog>
}