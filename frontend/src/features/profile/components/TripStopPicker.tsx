import { useEffect, useRef, useState, type FormEvent } from 'react'
import { Check, Plus, Route } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { PlaceLabel } from '@/shared/api/places'
import type { ApiRequest } from '@/shared/types/api'
import { useTravelTripPages } from '../hooks/useTravelTripPages'
import { saveTravelTrip, setTripStop } from '../api/travelPassport'

type Props = { request: ApiRequest; username: string; place: PlaceLabel }
const input = 'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 text-foreground'

export default function TripStopPicker({ request, username, place }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const [open, setOpen] = useState(false)
  const [creating, setCreating] = useState(false)
  const [pending, setPending] = useState(false)
  const [error, setError] = useState(false)
  const [notice, setNotice] = useState('')
  const [changes, setChanges] = useState<Record<string, boolean>>({})
  const controller = useRef<AbortController | null>(null)
  const newId = useRef('')
  const page = useTravelTripPages(request, username, place.id, open)
  useEffect(() => () => controller.current?.abort(), [])

  async function write(task: (signal: AbortSignal) => Promise<void>, id: string, add: boolean) {
    if (controller.current) return
    const current = new AbortController()
    controller.current = current
    setPending(true)
    setError(false)
    setNotice('')
    try {
      await task(current.signal)
      if (current.signal.aborted) return
      setChanges(prev => ({ ...prev, [id]: add }))
      setNotice(add ? 'added' : 'removed')
      if (creating) {
        newId.current = ''
        setCreating(false)
        page.retry()
      }
    } catch {
      if (!current.signal.aborted) setError(true)
    } finally {
      controller.current = null
      if (!current.signal.aborted) setPending(false)
    }
  }

  function create(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const data = new FormData(event.currentTarget)
    const title = String(data.get('title')).trim()
    const startDate = String(data.get('start'))
    const endDate = String(data.get('end'))
    if (!title || endDate < startDate) { setError(true); return }
    newId.current ||= crypto.randomUUID()
    const trip = { id:newId.current, title, destination:place.name, startDate, endDate, shared:false, current:false, lookingForCompanion:false }
    void write(async signal => { await saveTravelTrip(request, trip, signal, place.id) }, trip.id, true)
  }

  return <Dialog open={open} onOpenChange={value => {
    if (pending) return
    setOpen(value)
    setNotice('')
    setCreating(false)
    setError(false)
    setChanges({})
    newId.current = ''
  }}>
    <DialogTrigger asChild><Button variant="outline" className="h-auto min-h-control-touch whitespace-normal text-ui-label"><Route size={17}/>{t('discover.addToTrip')}</Button></DialogTrigger>
    <DialogContent className="max-h-[85dvh] grid-cols-[minmax(0,1fr)] overflow-y-auto wrap-anywhere">
      <DialogTitle>{t('discover.addToTrip')} · {place.name}</DialogTitle>
      <DialogDescription>{t('discover.privateStops')}</DialogDescription>
      {error && <p role="alert">{t('profile.tripWriteFailed')}</p>}
      {notice && <p role="status" className="text-primary">{t(notice === 'added' ? 'discover.stopAdded' : 'discover.stopRemoved')}</p>}
      {creating ? <form className="grid min-w-0 grid-cols-[minmax(0,1fr)] gap-3 [&>label]:min-w-0" onSubmit={create}>
        <label>{t('profile.tripTitle')}<input name="title" className={input} maxLength={120} required defaultValue={place.name}/></label>
        <label>{t('profile.tripStart')}<input name="start" className={input} type="date" min="1900-01-01" max="2100-12-31" required/></label>
        <label>{t('profile.tripEnd')}<input name="end" className={input} type="date" min="1900-01-01" max="2100-12-31" required/></label>
        <Button type="submit" className="h-auto min-h-control-touch min-w-0 whitespace-normal py-2" disabled={pending}>{t('discover.createPrivate')}</Button>
        <Button type="button" disabled={pending} variant="ghost" onClick={() => { setCreating(false); setError(false) }}>{t('common.cancel')}</Button>
      </form> : <>
        {page.trips.map(trip => {
          const included = changes[trip.id] ?? !!trip.stops?.some(stop => stop.id === place.id)
          return <Button key={trip.id} className="h-auto min-h-control-touch justify-between gap-3 whitespace-normal text-left" variant={included ? 'secondary' : 'outline'}
            aria-pressed={included} disabled={pending} onClick={() => void write(signal => setTripStop(request,trip.id,place.id,!included,signal),trip.id,!included)}>
            <span className="min-w-0 wrap-anywhere">{trip.title}<small className="block">{formatUiDate(trip.startDate, locale, {dateStyle:'medium', timeZone:'UTC'})}</small></span>
            {included ? <><Check size={16}/>{t('discover.removeStop')}</> : <Plus size={16}/>}
          </Button>
        })}
        {page.busy ? <p role="status">{t('common.loadingDots')}</p> : page.error ? <Button variant="outline" onClick={page.retry}>{t('common.retry')}</Button>
          : page.cursor ? <Button variant="ghost" onClick={() => void page.more()}>{t('profile.loadMoreTrips')}</Button>
          : !page.trips.length && <p>{t('profile.noTrips')}</p>}
        <Button className="h-auto min-h-control-touch whitespace-normal" disabled={pending} onClick={() => { setCreating(true); setError(false); setNotice('') }}><Plus size={16}/>{t('profile.addTrip')}</Button>
      </>}
    </DialogContent>
  </Dialog>
}
