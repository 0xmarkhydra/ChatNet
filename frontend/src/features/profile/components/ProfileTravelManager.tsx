import { useContext, useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { Settings2, Plus, Pencil, Trash2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import { readTravelTrips, TravelRequestError, type TravelTrip, type TravelVisibility } from '../api/travelPassport'
import { executeTravelMutation, verifyTravelMutation, isDefinitiveTravelFailure, checkTravelBaseline, type TravelBaseline, type TravelMutation } from '../api/travelMutation'
import { createTravelRecovery, type TravelDraft } from '../lib/travelRecovery'
import { createSessionMutationEngine } from '@/shared/lib/mutationEngine'
import { SessionContext } from '@/shared/context/SessionContext'
import { useLatest } from '@/shared/hooks/useLatest'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const field = 'grid min-w-0 gap-1 text-sm font-semibold'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground focus-visible:outline-2 focus-visible:outline-ring'
const options = ['private', 'counts', 'details'] as const
const visibilityKeys = { private: 'profile.passportPrivate', counts: 'profile.passportCounts', details: 'profile.passportDetails' } as const

function TravelManagerBody({ request, username, accountId, isCurrent, canWrite, initialVisibility, onChanged, onBusy }: {
  request: ProfileRequest; username: string; accountId: number; isCurrent: () => boolean; canWrite: boolean; initialVisibility: TravelVisibility; onChanged: () => void; onBusy: (busy: boolean) => void
}) {
  const t = useUiTranslation()
  const [visibility, setVisibility] = useState(initialVisibility)
  const [savedVisibility, setSavedVisibility] = useState(initialVisibility)
  const [trips, setTrips] = useState<TravelTrip[]>([])
  const [cursor, setCursor] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [listError, setListError] = useState(false)
  const [error, setError] = useState<'conflict' | 'failed' | null>(null)
  const [recovery] = useState(() => {
    try {
      if (!navigator.locks) throw new Error('Travel recovery lock unavailable')
      const journal = createTravelRecovery(window.localStorage, accountId)
      return { journal, pending: journal.read(), draft: journal.readDraft() }
    } catch { return { journal: null, pending: null, draft: null } }
  })
  const [pending, setPending] = useState<TravelMutation | null>(recovery.pending)
  const [storageFailed, setStorageFailed] = useState(!recovery.journal)
  const [draft, setDraft] = useState<TravelTrip | null>(recovery.pending?.kind === 'save' ? recovery.pending.trip : recovery.draft?.trip ?? null)
  const [original, setOriginal] = useState<TravelTrip | null>(recovery.draft?.original ?? null)
  const [savedDraft, setSavedDraft] = useState<TravelDraft | null>(recovery.draft)
  const draftSaved = !!draft && JSON.stringify(savedDraft) === JSON.stringify({ trip: draft, original })
  const [confirmDiscard, setConfirmDiscard] = useState(false)
  const engine = useMemo(() => createSessionMutationEngine(), [])
  const writable = useLatest(canWrite)
  const [confirmId, setConfirmId] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [revision, setRevision] = useState(0)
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
  async function mutate(intent: TravelMutation, verifyOnly = false, baseline?: TravelBaseline) {
    const journal = recovery.journal
    if (!journal || storageFailed || !isCurrent() || !canWrite || operation.current || list.current || (!verifyOnly && (pending || listError))) return
    if (navigator.onLine === false) { setError('failed'); return }
    const controller = new AbortController()
    const current = () => !controller.signal.aborted && isCurrent()
    const guardedRequest: ProfileRequest = (path, init) => {
      if (!current()) return Promise.reject(new Error('Travel session changed'))
      return request(path, init)
    }
    operation.current = controller
    setBusy(true); onBusy(true); setError(null)
    try {
      await journal.locked(async () => {
        if (!current() || !writable.current) return
        const stored = journal.read()
        setPending(stored)
        if (verifyOnly) {
          if (!stored || JSON.stringify(stored) !== JSON.stringify(intent)) return
        } else {
          if (stored) return
          if (baseline) await checkTravelBaseline(guardedRequest, username, baseline, controller.signal)
          if (!current() || !writable.current) return
          if (intent.kind === 'save') {
            const nextDraft = { trip: intent.trip, original }
            journal.writeDraft(nextDraft)
            setSavedDraft(nextDraft)
          }
          journal.write(intent)
          setPending(intent)
        }
        try {
          await engine.runOptimistic('travel:' + accountId, {
            isCurrent: current,
            preview: () => {},
            request: async () => {
              if (!verifyOnly) return executeTravelMutation(guardedRequest, username, intent, controller.signal)
              const result = await verifyTravelMutation(guardedRequest, username, intent, controller.signal)
              if (!result) throw new Error('Travel write remains unconfirmed')
              return result
            },
            commit: result => {
              if (result.kind === 'save') clearSavedDraft(result.trip.id)
              journal.write(null)
              setPending(null)
              if (result.kind === 'save') {
                setTrips(previous => [result.trip, ...previous.filter(item => item.id !== result.trip.id)])
                setDraft(previous => previous?.id === result.trip.id ? null : previous)
                setOriginal(null)
              } else if (result.kind === 'delete') {
                setTrips(previous => previous.filter(item => item.id !== result.id))
                setConfirmId(null)
              } else {
                setVisibility(result.visibility); setSavedVisibility(result.visibility)
              }
              onChanged(); reload()
            },
            rollback: () => {},
          })
        } catch (err) {
          if (!verifyOnly && current() && isDefinitiveTravelFailure(err)) {
            journal.write(null); setPending(null)
          }
          throw err
        }
      })
    } catch (err) {
      if (current()) {
        try { setPending(journal.read()) } catch { setStorageFailed(true) }
        setError(err instanceof TravelRequestError && err.status === 409 ? 'conflict' : 'failed')
      }
    } finally {
      if (!controller.signal.aborted) { operation.current = null; setBusy(false); onBusy(false) }
    }
  }
  async function discardRecovery() {
    const journal = recovery.journal
    if (!journal || !pending || !canWrite || !isCurrent() || operation.current) return
    const controller = new AbortController()
    const current = () => !controller.signal.aborted && isCurrent()
    operation.current = controller
    setBusy(true); onBusy(true); setError(null)
    try {
      await journal.locked(async () => {
        if (!current() || !writable.current) return
        const stored = journal.read()
        if (!stored || JSON.stringify(stored) !== JSON.stringify(pending)) { setPending(stored); return }
        if (stored.kind === 'save') clearSavedDraft(stored.trip.id)
        journal.write(null); setPending(null)
        if (stored.kind === 'save') { setDraft(previous => previous?.id === stored.trip.id ? null : previous); setOriginal(null) }
        setConfirmId(null)
        onChanged(); reload()
      })
    } catch {
      if (current()) setError('failed')
    } finally {
      if (!controller.signal.aborted) { operation.current = null; setBusy(false); onBusy(false); setConfirmDiscard(false) }
    }
  }
  function clearSavedDraft(id: string) {
    const journal = recovery.journal
    if (!journal) return
    const stored = journal.readDraft()
    if (stored?.trip.id !== id) return
    // All writers hold the same account lock; an observed pending save owns this UUID.
    journal.writeDraft(null)
    setSavedDraft(null)
  }
  async function storeDraft(next: TravelDraft | null) {
    const journal = recovery.journal
    if (!journal || storageFailed || !isCurrent() || operation.current || pending) return
    const controller = new AbortController()
    operation.current = controller
    setBusy(true); onBusy(true); setError(null)
    try {
      await journal.locked(async () => {
        if (controller.signal.aborted || !isCurrent()) return
        const stored = journal.read()
        if (stored) { setPending(stored); return }
        journal.writeDraft(next)
        setSavedDraft(next)
        if (!next) { setDraft(null); setOriginal(null) }
      })
    } catch {
      if (!controller.signal.aborted && isCurrent()) setError('failed')
    } finally {
      if (!controller.signal.aborted) { operation.current = null; setBusy(false); onBusy(false) }
    }
  }
  function createTrip() {
    setError(null); setConfirmId(null); setOriginal(null)
    setDraft({ id: crypto.randomUUID(), title: '', destination: '', startDate: '', endDate: '', shared: false, current: false, lookingForCompanion: false })
  }
  function submit(event: FormEvent) {
    event.preventDefault()
    if (!draft || !draft.title.trim() || !draft.destination.trim() || !draft.startDate || !draft.endDate || draft.endDate < draft.startDate || (draft.lookingForCompanion && !draft.current)) return
    const value = { ...draft, title: draft.title.trim(), destination: draft.destination.trim() }
    void mutate({ kind: 'save', trip: value }, false, original ? { kind: 'trip', trip: original } : undefined)
  }
  const disabled = busy || loading || listError || Boolean(pending) || storageFailed || !canWrite
  return <div className="grid min-w-0 gap-4">
    {storageFailed && <p role="alert" className="m-0 text-sm text-danger">{t('profile.travelRecoveryUnavailable')}</p>}
    {pending && <section className="grid gap-2 rounded-ui-lg border border-border p-3">
      <strong>{t('common.mutationRecovery.unconfirmed')}</strong>
      <p className="m-0 text-sm text-muted-foreground">{t('profile.travelRecoveryHint')}</p>
      <div className="flex flex-wrap gap-2">
        <Button variant="outline" disabled={busy || loading || storageFailed || !canWrite} onClick={() => void mutate(pending, true)}>{t('profile.travelRecoveryVerify')}</Button>
        <Button variant="outline" disabled={busy || storageFailed || !canWrite} onClick={() => setConfirmDiscard(value => !value)}>{t('profile.travelRecoveryDiscard')}</Button>
        {confirmDiscard && <Button variant="destructive" disabled={busy || !canWrite} onClick={() => void discardRecovery()}>{t('common.confirm')}</Button>}
      </div>
      {confirmDiscard && <p className="m-0 text-sm text-muted-foreground">{t('profile.travelRecoveryDiscardHint')}</p>}
    </section>}
    <form className="grid gap-2 rounded-ui-lg border border-border p-3" onSubmit={event => {
      event.preventDefault()
      void mutate({ kind: 'visibility', visibility }, false, { kind: 'visibility', visibility: savedVisibility })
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
      <Button variant="outline" disabled={busy || !!draft || Boolean(pending) || storageFailed} onClick={createTrip}><Plus size={16} aria-hidden="true" />{t('profile.addTrip')}</Button>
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
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={busy || Boolean(pending)} onClick={() => void storeDraft(null)}>{t('common.cancel')}</Button><Button type="button" variant="outline" disabled={busy || Boolean(pending) || storageFailed || draftSaved} onClick={() => void storeDraft({ trip: draft, original })}>{t(draftSaved ? 'profile.travelDraftSaved' : 'profile.travelSaveDraft')}</Button><Button type="submit" disabled={disabled}>{t('common.save')}</Button></div>
    </form>}
    {loading && <p role="status" aria-busy="true">{t('common.loading')}</p>}
    {listError && <div role="alert"><p>{t('profile.tripsUnavailable')}</p><Button variant="outline" disabled={busy} onClick={reload}>{t('common.retry')}</Button></div>}
    {!loading && !listError && trips.length === 0 && <p>{t('profile.noTrips')}</p>}
    <ul className="m-0 grid list-none gap-2 p-0">
      {trips.map(item => <li key={item.id} className="grid min-w-0 gap-2 rounded-ui-md border border-border p-3">
        <div className="min-w-0 wrap-anywhere"><strong>{item.title}</strong><p className="m-0 text-sm">{item.destination}</p><p className="m-0 text-xs text-muted-foreground">{item.shared ? t('profile.tripShared') : t('profile.passportPrivate')}</p></div>
        {confirmId === item.id ? <div className="grid gap-2"><p className="m-0 text-sm">{t('profile.tripDeleteConfirm')}</p><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={busy} onClick={() => setConfirmId(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={disabled} onClick={() => void mutate({ kind: 'delete', id: item.id }, false, { kind: 'trip', trip: item })}>{t('common.confirm')}</Button></div></div> :
          <div className="flex flex-wrap gap-2"><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setOriginal(item); setDraft(item); setError(null) }}><Pencil size={16} aria-hidden="true" />{t('common.edit')}</Button><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setConfirmId(item.id); setError(null) }}><Trash2 size={16} aria-hidden="true" />{t('profile.deleteTrip')}</Button></div>}
      </li>)}
    </ul>
    {cursor && !listError && <Button variant="outline" disabled={disabled} onClick={() => void loadMore()}>{t('profile.loadMoreTrips')}</Button>}
    {busy && <p role="status">{t('common.saving')}</p>}
  </div>
}

type ManagerProps = { request?: ProfileRequest; username: string; sessionKey?: string; passport: TravelPassportState }

export default function ProfileTravelManager({ request, username, sessionKey, passport }: ManagerProps) {
  const context = useContext(SessionContext)
  if (!request || !context || !sessionKey || context.session.sessionId !== sessionKey ||
      context.session.user.username.trim().toLowerCase() !== username.trim().toLowerCase()) return null
  const accountId = context.session.user.id
  const isCurrent = () => {
    const current = context.sessionRef.current
    return !!current && current.sessionId === sessionKey && current.user.id === accountId &&
      current.user.username.trim().toLowerCase() === username.trim().toLowerCase()
  }
  return <ScopedTravelManager key={sessionKey + ':' + username} request={request} username={username} accountId={accountId} isCurrent={isCurrent} passport={passport}/>
}

function ScopedTravelManager({ request, username, accountId, isCurrent, passport }: {
  request: ProfileRequest; username: string; accountId: number; isCurrent: () => boolean; passport: TravelPassportState
}) {
  const t = useUiTranslation()
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const [initialVisibility, setInitialVisibility] = useState<TravelVisibility>('counts')
  const canWrite = !!passport.data?.isOwner && !passport.busy && !passport.error
  return <Dialog open={open} onOpenChange={next => {
    if (busy) return
    if (next && !canWrite) return
    if (next && passport.data) setInitialVisibility(passport.data.visibility)
    setOpen(next)
  }}>
    <DialogTrigger asChild><Button variant="outline" className="min-h-control-touch rounded-full border-primary/25 bg-card px-4 text-primary hover:bg-accent cursor-pointer disabled:cursor-default" disabled={!canWrite}><Settings2 size={18} aria-hidden="true" />{t('profile.managePassport')}</Button></DialogTrigger>
    <DialogContent showCloseButton={!busy}>
      <DialogTitle>{t('profile.managePassport')}</DialogTitle>
      <DialogDescription>{t('profile.managePassportHint')}</DialogDescription>
      {open && <TravelManagerBody request={request} username={username} accountId={accountId} isCurrent={isCurrent} canWrite={canWrite} initialVisibility={initialVisibility} onChanged={passport.retry} onBusy={setBusy} />}
    </DialogContent>
  </Dialog>
}