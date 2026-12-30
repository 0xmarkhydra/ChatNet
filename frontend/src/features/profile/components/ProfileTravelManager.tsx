import { useContext, useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { Settings2, Plus, Pencil, Trash2, Route, ImagePlus } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import { readTravelTrips, TravelRequestError, type TravelTrip, type TravelVisibility } from '../api/travelPassport'
import { executeTravelMutation, verifyTravelMutation, isDefinitiveTravelFailure, type TravelMutation } from '../api/travelMutation'
import { createTravelRecovery } from '../lib/travelRecovery'
import { createSessionMutationEngine } from '@/shared/lib/mutationEngine'
import { SessionContext } from '@/shared/context/SessionContext'
import { useLatest } from '@/shared/hooks/useLatest'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import TravelCover from './TravelCover'
import { uploadStagePhotos } from '../api/travelResources'
import { attachmentRequestBody } from '@/shared/utils/media'
import TripCreateForm from './TripCreateForm'
import { TripDestinationPicker, plannerDays } from './TripPlannerFields'
import { finishTripSetup, persistTripSetup, readTripSetup, type TripSetup } from './TripPlannerSetup'
import type { TripStage } from '../api/travelResources'

const field = 'grid min-w-0 gap-1 text-sm font-semibold'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground focus-visible:outline-2 focus-visible:outline-ring'
const options = ['private', 'counts', 'details'] as const
const visibilityKeys = { private: 'profile.passportPrivate', counts: 'profile.passportCounts', details: 'profile.passportDetails' } as const

function newTrip(): TravelTrip {
  return { id: crypto.randomUUID(), title: '', destination: '', startDate: '', endDate: '', shared: false, current: false, lookingForCompanion: false }
}

// A new trip starts two weeks out so that only the destination is left to choose.
function plannedTrip(destination = 'Ninh Bình'): TravelTrip {
  const day = (ahead: number) => { const date = new Date(); date.setDate(date.getDate() + ahead); return date.toLocaleDateString('sv') }
  return { ...newTrip(), destination, startDate: day(14), endDate: day(15) }
}

function TravelManagerBody({ request, username, accountId, isCurrent, canWrite, initialVisibility, onChanged, onBusy, createOnOpen, onCreated, provinces = [], destination, editTrip, inline, coverSrc, coverFor, onFormClose }: {
  createOnOpen?: boolean
  onCreated?: (id: string) => void
  provinces?: string[]
  destination?: string
  editTrip?: TravelTrip
  inline?: boolean
  coverSrc?: string
  coverFor?: (destination:string,start:string,end:string)=>string|undefined
  onFormClose?: () => void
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
  const [failureStatus, setFailureStatus] = useState<number | null>(null)
  const [recovery] = useState(() => {
    try {
      if (!navigator.locks) throw new Error('Travel recovery lock unavailable')
      const journal = createTravelRecovery(window.localStorage, accountId)
      return { journal, pending: journal.read() }
    } catch { return { journal: null, pending: null } }
  })
  const setupKey = 'sovo:travel:trip-plan:v1:' + accountId
  const [setupRecovery] = useState(() => {
    try { return { value: inline && createOnOpen ? readTripSetup(setupKey) : null, failed: false } }
    catch { return { value: null, failed: true } }
  })
  const [setup, setSetup] = useState<TripSetup | null>(setupRecovery.value)
  const [planStages] = useState<TripStage[]>(setupRecovery.value?.stages ?? [])
  const [invitees] = useState<string[]>(setupRecovery.value?.invitees ?? [])
  const [setupFailed, setSetupFailed] = useState(setupRecovery.failed)
  const [discardSetup, setDiscardSetup] = useState(false)
  const [pending, setPending] = useState<TravelMutation | null>(recovery.pending)
  const [storageFailed, setStorageFailed] = useState(!recovery.journal)
  const [draft, setDraft] = useState<TravelTrip | null>(() => recovery.pending?.kind === 'save' ? recovery.pending.trip : !recovery.pending && recovery.journal ? editTrip ?? (createOnOpen ? (setupRecovery.value?.confirmed ? null : setupRecovery.value?.trip ?? plannedTrip(destination)) : null) : null)
  const [confirmDiscard, setConfirmDiscard] = useState(false)
  const [newCover, setNewCover] = useState<{ image: ReturnType<typeof attachmentRequestBody>; preview: string } | null>(null)
  const [coverUpload, setCoverUpload] = useState<'busy' | 'failed' | null>(null)
  useEffect(() => () => { if (newCover) URL.revokeObjectURL(newCover.preview) }, [newCover])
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
  function storeSetup(value: TripSetup | null) {
    persistTripSetup(setupKey, value)
    setSetup(value)
  }
  async function completeSetup(value: TripSetup, controller: AbortController, guardedRequest: ProfileRequest) {
    try {
      if(!recovery.journal) throw Error('Travel recovery unavailable')
      await recovery.journal.locked(async()=>{
        if(controller.signal.aborted || !isCurrent()) return
        const stored=readTripSetup(setupKey)
        if(!stored?.confirmed || stored.trip.id!==value.trip.id) throw Error('Trip plan changed')
        await finishTripSetup(guardedRequest,stored,controller.signal,storeSetup)
        if (!controller.signal.aborted && isCurrent()) {
          storeSetup(null); setSetupFailed(false); onFormClose?.()
        }
      })
    } catch (err) { if (!controller.signal.aborted && isCurrent()) { setSetupFailed(true); setFailureStatus(err instanceof TravelRequestError ? err.status : null) } }
  }
  async function retrySetup() {
    if (!setup?.confirmed || operation.current || !canWrite || !isCurrent()) return
    const controller = new AbortController()
    operation.current = controller
    setBusy(true); onBusy(true); setSetupFailed(false); setFailureStatus(null)
    try {
      await completeSetup(setup,controller,(path,init)=>{
        if(controller.signal.aborted || !isCurrent()) return Promise.reject(Error('Travel session changed'))
        return request(path,init)
      })
      if (!controller.signal.aborted && isCurrent()) { onChanged(); reload() }
    } finally {
      if (!controller.signal.aborted) { operation.current=null; setBusy(false); onBusy(false) }
    }
  }
  async function mutate(intent: TravelMutation, verifyOnly = false, planned: TripSetup | null = setup) {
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
    setBusy(true); onBusy(true); setError(null); setFailureStatus(null)
    let confirmedPlan: TripSetup | null = null
    try {
      await journal.locked(async () => {
        if (!current() || !writable.current) return
        const stored = journal.read()
        setPending(stored)
        if (verifyOnly) {
          if (!stored || JSON.stringify(stored) !== JSON.stringify(intent)) return
        } else {
          if (stored) return
          if(inline && createOnOpen && intent.kind==='save') {
            const existing=readTripSetup(setupKey)
            if(existing && (existing.confirmed || existing.trip.id!==intent.trip.id)) throw Error('Another plan is pending')
            storeSetup(planned)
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
              if (result.kind === 'save' && planned?.trip.id === result.trip.id && !planned.confirmed) {
                confirmedPlan = {...planned,trip:result.trip,confirmed:true}
                storeSetup(confirmedPlan)
              }
              journal.write(null)
              setPending(null)
              if (result.kind === 'save') {
                setTrips(previous => [result.trip, ...previous.filter(item => item.id !== result.trip.id)])
                setDraft(previous => previous?.id === result.trip.id ? null : previous)
              } else if (result.kind === 'delete') {
                setTrips(previous => previous.filter(item => item.id !== result.id))
                setConfirmId(null)
              } else {
                setVisibility(result.visibility); setSavedVisibility(result.visibility)
              }
              if (!confirmedPlan) { onChanged(); reload() }
              if (inline && !confirmedPlan && (result.kind === 'save' || result.kind === 'delete')) onFormClose?.()
              if (createOnOpen && !confirmedPlan && result.kind === 'save') onCreated?.(result.trip.id)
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
      if (confirmedPlan && current()) {
        await completeSetup(confirmedPlan,controller,guardedRequest)
        if (current()) { onChanged(); reload() }
      }
    } catch (err) {
      if (current()) {
        try { setPending(journal.read()) } catch { setStorageFailed(true) }
        setFailureStatus(err instanceof TravelRequestError ? err.status : null)
        setError(err instanceof TravelRequestError && err.status === 409 && intent.kind === 'save' ? 'conflict' : 'failed')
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
        if (stored.kind === 'save') {
          const savedPlan = readTripSetup(setupKey)
          if (savedPlan?.trip.id === stored.trip.id && !savedPlan.confirmed) storeSetup(null)
        }
        journal.write(null); setPending(null)
        if (stored.kind === 'save') setDraft(previous => previous?.id === stored.trip.id ? null : previous)
        setConfirmId(null)
        onChanged(); reload()
      })
    } catch {
      if (current()) setError('failed')
    } finally {
      if (!controller.signal.aborted) { operation.current = null; setBusy(false); onBusy(false); setConfirmDiscard(false) }
    }
  }
  async function pickCover(file: File) {
    setCoverUpload('busy')
    try {
      const [uploaded] = await uploadStagePhotos(request, [file])
      if (!isCurrent()) return
      setNewCover({ image: attachmentRequestBody(uploaded), preview: URL.createObjectURL(file) })
      setCoverUpload(null)
    } catch { setCoverUpload('failed') }
  }
  function createTrip() {
    setError(null); setConfirmId(null)
    setDraft(newTrip())
  }
  function submit(event: FormEvent) {
    event.preventDefault()
    if (!draft || (!createOnOpen && !draft.title.trim()) || !draft.destination.trim() || !draft.startDate || !draft.endDate || draft.endDate < draft.startDate || (draft.lookingForCompanion && !draft.current)) return
    if (coverUpload === 'busy') return
    const value = { ...draft, title: draft.title.trim() || t('profile.tripAutoTitle', { place: draft.destination.trim() }).slice(0, 120), destination: draft.destination.trim(), ...(newCover && { coverImage: newCover.image, cover: undefined }) }
    if (inline && createOnOpen && (planStages.length || invitees.length)) {
      const days=plannerDays(value.startDate,value.endDate)
      if (planStages.some(s=>!days.includes(s.day)||!(s.note.trim()||s.placeId))) { setSetupFailed(true); return }
      const planned: TripSetup = {trip:value,stages:planStages,invitees,confirmed:false}
      setSetupFailed(false)
      void mutate({kind:'save',trip:value},false,planned)
    } else void mutate({ kind: 'save', trip: value })
  }
  const coverField = draft && <>
      <div className="relative h-44 overflow-hidden rounded-ui-lg">
        <TravelCover src={newCover?.preview ?? draft.cover?.url ?? coverFor?.(draft.destination,draft.startDate,draft.endDate) ?? coverSrc} destination={draft.destination} className="absolute inset-0 size-full"/>
        <label className="absolute end-2 top-2 flex min-h-control-touch cursor-pointer items-center gap-2 rounded-full bg-card px-4 text-ui-label font-semibold text-foreground shadow-ui-sm hover:text-primary has-focus-visible:outline-2 has-focus-visible:outline-ring has-disabled:cursor-wait has-disabled:opacity-60">
          <ImagePlus size={18} aria-hidden="true" />
          {t(coverUpload === 'busy' ? 'common.loading' : newCover || draft.cover?.url ? 'common.ui.changeCover' : 'profile.addCover')}
          <input type="file" accept="image/*" className="sr-only" disabled={busy || Boolean(pending) || coverUpload === 'busy' || !canWrite}
            onChange={event => { const file = event.target.files?.[0]; event.target.value = ''; if (file) void pickCover(file) }} />
        </label>
      </div>
      {coverUpload === 'failed' && <p role="alert" className="m-0 text-sm text-danger">{t('profile.tripCoverFailed')}</p>}
  </>
  const disabled = busy || loading || listError || Boolean(pending) || storageFailed || !canWrite
  return <div className="grid min-w-0 gap-4">
    {setup?.confirmed && !pending && <section className="grid gap-3 rounded-ui-lg border border-border bg-card p-4">
      <strong>{setup.trip.title}</strong>
      <p role="status" className="text-ui-label">{t('profile.previewItinerary')}: {setup.stages.length} / {t('profile.travelMembers')}: {setup.invitees.length} / {t('profile.travelPending')}</p>
      <div className="flex gap-2"><Button type="button" disabled={busy || !canWrite} onClick={()=>void retrySetup()}>{t('common.retry')}</Button><Button type="button" variant="outline" disabled={busy} onClick={()=>setDiscardSetup(v=>!v)}>{t('profile.travelRecoveryDiscard')}</Button></div>
      {discardSetup&&<div className="grid gap-2"><p className="text-ui-caption">{t('profile.travelRecoveryDiscardHint')}</p><Button type="button" variant="destructive" disabled={busy} onClick={()=>{try{storeSetup(null);onFormClose?.()}catch{setSetupFailed(true)}}}>{t('common.confirm')}</Button></div>}
    </section>}
    {setupFailed && <p role="alert" className="text-ui-label text-danger">{t(setup?.confirmed ? 'profile.tripSetupIncomplete' : 'profile.tripPlanInvalid')}{failureStatus != null && ' (HTTP ' + failureStatus + ')'}</p>}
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
    {!inline && <form className="grid gap-2 rounded-ui-lg border border-border p-3" onSubmit={event => {
      event.preventDefault()
      void mutate({ kind: 'visibility', visibility })
    }}>
      <label className={field}>{t('profile.passportVisibility')}
        <select className={input} value={visibility} disabled={busy || Boolean(pending)} onChange={event => setVisibility(event.target.value as TravelVisibility)}>
          {options.map(option => <option key={option} value={option}>{t(visibilityKeys[option])}</option>)}
        </select>
      </label>
      <Button type="submit" disabled={disabled || visibility === savedVisibility}>{t('common.saveChanges')}</Button>
    </form>}
    {error && <p role="alert" className="m-0 text-sm text-danger">{t(error === 'conflict' ? 'profile.tripConflict' : 'profile.tripWriteFailed')}{failureStatus != null && ' (HTTP ' + failureStatus + ')'}</p>}
    {!inline && <div className="flex flex-wrap items-center justify-between gap-2">
      <h3 className="m-0 font-bold">{t('profile.manageTrips')}</h3>
      <Button variant="outline" disabled={disabled || !!draft} onClick={createTrip}><Plus size={16} aria-hidden="true" />{t('profile.addTrip')}</Button>
    </div>}
    {draft && createOnOpen && <TripCreateForm draft={draft} provinces={provinces} disabled={busy || Boolean(pending)} submitDisabled={disabled || coverUpload === 'busy'} cover={coverField} onChange={setDraft} onSubmit={submit} />}
    {draft && !createOnOpen && <form onSubmit={submit} className={inline ? '@container grid min-w-0 gap-4 @min-[720px]:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]' : 'grid gap-3 rounded-ui-lg border border-border p-3'}>
      <div className={inline ? 'grid content-start gap-4 rounded-ui-xl border border-border-subtle bg-card p-5' : 'contents'}>
      <label className={field}>{t('profile.tripTitle')}<Input className="h-control-touch" value={draft.title} required maxLength={120} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, title: event.target.value })} /></label>
      {inline ? <TripDestinationPicker request={request} value={draft.destination} disabled={busy || Boolean(pending)} onChange={destination=>setDraft({...draft,destination})}/> : <label className={field}>{t('profile.tripDestination')}<input className={input} value={draft.destination} required maxLength={160} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, destination: event.target.value })} /></label>}
      <div className={inline ? 'grid gap-3 sm:grid-cols-2' : 'contents'}>
      <label className={field}>{t('profile.tripStart')}<Input type="date" className="h-control-touch" required min="1900-01-01" max="2100-12-31" value={draft.startDate} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, startDate: event.target.value })} /></label>
      <label className={field}>{t('profile.tripEnd')}<Input type="date" className="h-control-touch" required min={draft.startDate || "1900-01-01"} max="2100-12-31" value={draft.endDate} disabled={busy || Boolean(pending)} onChange={event => setDraft({ ...draft, endDate: event.target.value })} /></label>
      </div>
      </div>
      <div className={inline ? 'grid min-w-0 content-start gap-3 rounded-ui-xl border border-border-subtle bg-card p-5' : 'contents'}>
      {inline && coverField}
      {(['shared', 'current', 'lookingForCompanion'] as const).map(key => <label key={key} className="flex min-h-control-touch cursor-pointer flex-row-reverse items-center justify-between gap-3 rounded-ui-md border border-border-subtle px-3 text-sm has-checked:border-primary has-checked:bg-primary/5 has-disabled:cursor-not-allowed has-disabled:opacity-60">
        <input type="checkbox" className="size-5 accent-primary" checked={draft[key]} disabled={busy || Boolean(pending) || (key === "lookingForCompanion" && !draft.current)} onChange={event => setDraft({ ...draft, [key]: event.target.checked, ...(key === "current" && !event.target.checked ? { lookingForCompanion: false } : {}) })} />
        {t(key === 'shared' ? 'profile.tripShared' : key === 'current' ? 'profile.travelCurrentTrip' : 'profile.travelCompanion')}
      </label>)}
      <div className="mt-1 grid grid-cols-2 gap-2"><Button type="button" variant="outline" disabled={busy || Boolean(pending)} onClick={() => { setDraft(null); setError(null); if(inline) onFormClose?.() }}>{t('common.cancel')}</Button><Button type="submit" disabled={disabled || coverUpload === 'busy' || (inline && !draft.destination.trim())}>{t('common.save')}</Button></div>
      </div>
    </form>}
    {loading && <p role="status" aria-busy="true">{t('common.loading')}</p>}
    {listError && <div role="alert"><p>{t('profile.tripsUnavailable')}</p><Button variant="outline" disabled={busy} onClick={reload}>{t('common.retry')}</Button></div>}
    {!inline && !loading && !listError && trips.length === 0 && <p>{t('profile.noTrips')}</p>}
    <ul className="m-0 grid list-none gap-2 p-0">
      {(inline ? trips.filter(item => item.id === editTrip?.id) : trips).map(item => <li key={item.id} className="grid min-w-0 gap-2 rounded-ui-md border border-border p-3">
        <div className="min-w-0 wrap-anywhere"><strong>{item.title}</strong><p className="m-0 text-sm">{item.destination}</p><p className="m-0 text-xs text-muted-foreground">{item.shared ? t('profile.tripShared') : t('profile.passportPrivate')}</p></div>
        {confirmId === item.id ? <div className="grid gap-2"><p className="m-0 text-sm">{t('profile.tripDeleteConfirm')}</p><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={busy} onClick={() => setConfirmId(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={disabled} onClick={() => void mutate({ kind: 'delete', id: item.id })}>{t('common.confirm')}</Button></div></div> :
          <div className="flex flex-wrap gap-2"><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setDraft(item); setError(null) }}><Pencil size={16} aria-hidden="true" />{t('common.edit')}</Button><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setConfirmId(item.id); setError(null) }}><Trash2 size={16} aria-hidden="true" />{t('profile.deleteTrip')}</Button></div>}
      </li>)}
    </ul>
    {!inline && cursor && !listError && <Button variant="outline" disabled={disabled} onClick={() => void loadMore()}>{t('profile.loadMoreTrips')}</Button>}
    {busy && <p role="status">{t('common.saving')}</p>}
  </div>
}

type ManagerProps = { onCreated?:(id:string)=>void; outline?:boolean; inline?:boolean; coverSrc?:string; coverFor?:(destination:string,start:string,end:string)=>string|undefined; onFormClose?:()=>void; editTrip?:TravelTrip; compact?:boolean; createOnOpen?: boolean; /** Prefills a new trip. */ destination?: string; request?: ProfileRequest; username: string; sessionKey?: string; passport: TravelPassportState }

export default function ProfileTravelManager({ request, username, sessionKey, passport, createOnOpen, destination, compact, editTrip, inline, coverSrc, coverFor, onFormClose, outline, onCreated }: ManagerProps) {
  const context = useContext(SessionContext)
  if (!request || !context || !sessionKey || context.session.sessionId !== sessionKey ||
      context.session.user.username.trim().toLowerCase() !== username.trim().toLowerCase()) return null
  const accountId = context.session.user.id
  const isCurrent = () => {
    const current = context.sessionRef.current
    return !!current && current.sessionId === sessionKey && current.user.id === accountId &&
      current.user.username.trim().toLowerCase() === username.trim().toLowerCase()
  }
  return <ScopedTravelManager onCreated={onCreated} outline={outline} inline={inline} coverSrc={coverSrc} coverFor={coverFor} onFormClose={onFormClose} compact={compact} createOnOpen={createOnOpen} destination={destination} editTrip={editTrip} key={sessionKey + ':' + username} request={request} username={username} accountId={accountId} isCurrent={isCurrent} passport={passport}/>
}

function ScopedTravelManager({ request, username, accountId, isCurrent, passport, createOnOpen, destination, compact, editTrip, inline, coverSrc, coverFor, onFormClose, outline, onCreated }: {
  onCreated?: (id: string) => void
  outline?: boolean
  destination?: string
  compact?: boolean
  createOnOpen?: boolean
  editTrip?: TravelTrip
  inline?: boolean
  coverSrc?: string
  coverFor?: (destination:string,start:string,end:string)=>string|undefined
  onFormClose?: () => void
  request: ProfileRequest; username: string; accountId: number; isCurrent: () => boolean; passport: TravelPassportState
}) {
  const t = useUiTranslation()
  const [open, setOpen] = useState(false)
  const [busy, setBusy] = useState(false)
  const [initialVisibility, setInitialVisibility] = useState<TravelVisibility>('counts')
  const canWrite = !!passport.data?.isOwner && !passport.busy && !passport.error
  const provinces = passport.catalog?.provinces.map(item => item.name)
  if (inline) return <TravelManagerBody provinces={provinces} onCreated={onCreated} inline createOnOpen={createOnOpen} destination={destination} editTrip={editTrip} coverSrc={coverSrc} coverFor={coverFor} onFormClose={onFormClose} request={request} username={username} accountId={accountId} isCurrent={isCurrent} canWrite={canWrite} initialVisibility={passport.data?.visibility ?? 'counts'} onChanged={passport.retry} onBusy={setBusy}/>
  return <Dialog open={open} onOpenChange={next => {
    if (busy) return
    if (next && !canWrite) return
    if (next && passport.data) setInitialVisibility(passport.data.visibility)
    setOpen(next)
  }}>
    <DialogTrigger asChild>{editTrip ? <Button variant="outline" disabled={!canWrite}><Pencil size={16}/>{t('common.edit')}</Button> : createOnOpen ? <Button size="lg" variant={outline ? 'outline' : 'default'} disabled={!canWrite}>{outline ? <Route/> : <Plus/>}{t('profile.previewCreateTrip')}</Button> : compact ? <Button type="button" variant="outline" aria-label={t("profile.journeyDisplay")} className="min-h-control-touch gap-2 px-2 md:px-4" disabled={!canWrite}><Settings2 size={17}/><span className="hidden md:inline">{t("profile.journeyDisplay")}</span></Button> : <Button variant="outline" className="min-h-control-touch rounded-full border-primary/25 bg-card px-4 text-primary hover:bg-accent cursor-pointer disabled:cursor-default" disabled={!canWrite}><Settings2 size={18} aria-hidden="true" />{t('profile.managePassport')}</Button>}</DialogTrigger>
    <DialogContent showCloseButton={!busy} className={createOnOpen ? 'max-w-110 rounded-ui-xl' : undefined}>
      <DialogTitle>{t(editTrip ? 'common.edit' : createOnOpen ? 'profile.previewCreateTrip' : 'profile.managePassport')}</DialogTitle>
      <DialogDescription className={createOnOpen ? 'sr-only' : undefined}>{t('profile.managePassportHint')}</DialogDescription>
      {open && <TravelManagerBody inline={createOnOpen} coverFor={coverFor} provinces={provinces} onCreated={onCreated} onFormClose={createOnOpen ? () => { setBusy(false); setOpen(false) } : undefined} createOnOpen={createOnOpen} destination={destination} editTrip={editTrip} request={request} username={username} accountId={accountId} isCurrent={isCurrent} canWrite={canWrite} initialVisibility={initialVisibility} onChanged={passport.retry} onBusy={setBusy} />}
    </DialogContent>
  </Dialog>
}