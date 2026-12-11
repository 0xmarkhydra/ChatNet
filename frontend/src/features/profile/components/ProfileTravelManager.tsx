import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Settings2, Plus, Pencil, Trash2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import type { ProfileRequest } from '../api/profile'
import { readTravelTrips, saveTravelTrip, deleteTravelTrip, saveTravelVisibility, TravelRequestError, type TravelTrip, type TravelVisibility } from '../api/travelPassport'
import type { TravelPassportState } from '../hooks/useTravelPassport'

const field = 'grid min-w-0 gap-1 text-sm font-semibold'
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground focus-visible:outline-2 focus-visible:outline-ring'
const options = ['private', 'counts', 'details'] as const
const visibilityKeys = { private: 'profile.passportPrivate', counts: 'profile.passportCounts', details: 'profile.passportDetails' } as const

function TravelManagerBody({ request, username, initialVisibility, onChanged, onBusy }: {
  request: ProfileRequest; username: string; initialVisibility: TravelVisibility; onChanged: () => void; onBusy: (busy: boolean) => void
}) {
  const t = useUiTranslation()
  const [visibility, setVisibility] = useState(initialVisibility)
  const [savedVisibility, setSavedVisibility] = useState(initialVisibility)
  const [trips, setTrips] = useState<TravelTrip[]>([])
  const [cursor, setCursor] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [listError, setListError] = useState(false)
  const [error, setError] = useState<'conflict' | 'failed' | null>(null)
  const [draft, setDraft] = useState<TravelTrip | null>(null)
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
  async function mutate(action: (signal: AbortSignal) => Promise<void>) {
    if (operation.current || list.current) return
    const controller = new AbortController()
    operation.current = controller
    setBusy(true); onBusy(true); setError(null)
    try {
      await action(controller.signal)
      if (!controller.signal.aborted) { onChanged(); reload() }
    } catch (err) {
      if (!controller.signal.aborted) setError(err instanceof TravelRequestError && err.status === 409 ? 'conflict' : 'failed')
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
    void mutate(async signal => {
      await saveTravelTrip(request, value, signal)
      if (!signal.aborted) setDraft(null)
    })
  }
  const disabled = busy || loading
  return <div className="grid min-w-0 gap-4">
    <form className="grid gap-2 rounded-ui-lg border border-border p-3" onSubmit={event => {
      event.preventDefault()
      void mutate(async signal => {
        const result = await saveTravelVisibility(request, visibility, signal)
        if (!signal.aborted) setSavedVisibility(result)
      })
    }}>
      <label className={field}>{t('profile.passportVisibility')}
        <select className={input} value={visibility} disabled={busy} onChange={event => setVisibility(event.target.value as TravelVisibility)}>
          {options.map(option => <option key={option} value={option}>{t(visibilityKeys[option])}</option>)}
        </select>
      </label>
      <Button type="submit" disabled={disabled || visibility === savedVisibility}>{t('common.saveChanges')}</Button>
    </form>
    {error && <p role="alert" className="m-0 text-sm text-danger">{t(error === 'conflict' ? 'profile.tripConflict' : 'profile.tripWriteFailed')}</p>}
    <div className="flex flex-wrap items-center justify-between gap-2">
      <h3 className="m-0 font-bold">{t('profile.manageTrips')}</h3>
      <Button variant="outline" disabled={disabled || !!draft} onClick={createTrip}><Plus size={16} aria-hidden="true" />{t('profile.addTrip')}</Button>
    </div>
    {draft && <form onSubmit={submit} className="grid gap-3 rounded-ui-lg border border-border p-3">
      <label className={field}>{t('profile.tripTitle')}<input className={input} value={draft.title} required maxLength={120} disabled={busy} onChange={event => setDraft({ ...draft, title: event.target.value })} /></label>
      <label className={field}>{t('profile.tripDestination')}<input className={input} value={draft.destination} required maxLength={160} disabled={busy} onChange={event => setDraft({ ...draft, destination: event.target.value })} /></label>
      <label className={field}>{t('profile.tripStart')}<input type="date" className={input} required min="1900-01-01" max="2100-12-31" value={draft.startDate} disabled={busy} onChange={event => setDraft({ ...draft, startDate: event.target.value })} /></label>
      <label className={field}>{t('profile.tripEnd')}<input type="date" className={input} required min={draft.startDate || "1900-01-01"} max="2100-12-31" value={draft.endDate} disabled={busy} onChange={event => setDraft({ ...draft, endDate: event.target.value })} /></label>
      {(['shared', 'current', 'lookingForCompanion'] as const).map(key => <label key={key} className="flex min-h-control-touch items-center gap-2 text-sm">
        <input type="checkbox" className="size-5 accent-primary" checked={draft[key]} disabled={busy || (key === "lookingForCompanion" && !draft.current)} onChange={event => setDraft({ ...draft, [key]: event.target.checked, ...(key === "current" && !event.target.checked ? { lookingForCompanion: false } : {}) })} />
        {t(key === 'shared' ? 'profile.tripShared' : key === 'current' ? 'profile.travelCurrentTrip' : 'profile.travelCompanion')}
      </label>)}
      <div className="flex flex-wrap justify-end gap-2"><Button type="button" variant="outline" disabled={busy} onClick={() => { setDraft(null); setError(null) }}>{t('common.cancel')}</Button><Button type="submit" disabled={disabled}>{t('common.save')}</Button></div>
    </form>}
    {loading && <p role="status" aria-busy="true">{t('common.loading')}</p>}
    {listError && <div role="alert"><p>{t('profile.tripsUnavailable')}</p><Button variant="outline" disabled={busy} onClick={reload}>{t('common.retry')}</Button></div>}
    {!loading && !listError && trips.length === 0 && <p>{t('profile.noTrips')}</p>}
    <ul className="m-0 grid list-none gap-2 p-0">
      {trips.map(item => <li key={item.id} className="grid min-w-0 gap-2 rounded-ui-md border border-border p-3">
        <div className="min-w-0 wrap-anywhere"><strong>{item.title}</strong><p className="m-0 text-sm">{item.destination}</p><p className="m-0 text-xs text-muted-foreground">{item.shared ? t('profile.tripShared') : t('profile.passportPrivate')}</p></div>
        {confirmId === item.id ? <div className="grid gap-2"><p className="m-0 text-sm">{t('profile.tripDeleteConfirm')}</p><div className="flex flex-wrap gap-2"><Button variant="outline" disabled={busy} onClick={() => setConfirmId(null)}>{t('common.cancel')}</Button><Button variant="destructive" disabled={disabled} onClick={() => void mutate(async signal => { await deleteTravelTrip(request, item.id, signal); if (!signal.aborted) setConfirmId(null) })}>{t('common.confirm')}</Button></div></div> :
          <div className="flex flex-wrap gap-2"><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setDraft(item); setError(null) }}><Pencil size={16} aria-hidden="true" />{t('common.edit')}</Button><Button variant="outline" disabled={disabled || !!draft} onClick={() => { setConfirmId(item.id); setError(null) }}><Trash2 size={16} aria-hidden="true" />{t('profile.deleteTrip')}</Button></div>}
      </li>)}
    </ul>
    {cursor && !listError && <Button variant="outline" disabled={disabled} onClick={() => void loadMore()}>{t('profile.loadMoreTrips')}</Button>}
    {busy && <p role="status">{t('common.saving')}</p>}
  </div>
}

export default function ProfileTravelManager({ request, username, passport }: { request?: ProfileRequest; username: string; passport: TravelPassportState }) {
  const t = useUiTranslation()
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
      {open && <TravelManagerBody request={request} username={username} initialVisibility={initialVisibility} onChanged={passport.retry} onBusy={setBusy} />}
    </DialogContent>
  </Dialog>
}