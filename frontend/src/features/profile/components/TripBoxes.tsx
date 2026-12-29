import { useState, type FormEvent, type ReactNode } from 'react'
import { Plus, X } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import type { TravelTrip } from '../api/travelPassport'
import { addExpense, readExpenses, removeExpense, tripRoot, writeTravelResource, type PackingItem } from '../api/travelResources'
import { useTravelMutation, useTravelResources } from '../hooks/useTravelResources'
import { PageState } from './TravelResources'

const currencies = ['VND', 'JPY', 'KRW', 'THB', 'USD']

export function TripBox({ title, extra, children }: { title: string; extra?: ReactNode; children: ReactNode }) {
  return <section className="grid min-w-0 content-start gap-3 rounded-ui-xl border border-border-subtle bg-card p-4 sm:p-5">
    <h3 className="m-0 flex items-center justify-between gap-2 text-ui-section font-bold">{title}<span className="text-ui-label font-medium text-muted-foreground">{extra}</span></h3>
    {children}
  </section>
}

export function TripPacking({ request, trip, data }: { request: ProfileRequest; trip: TravelTrip; data: ReturnType<typeof useTravelResources<PackingItem>> }) {
  const t = useUiTranslation()
  const [name, setName] = useState('')
  const mutation = useTravelMutation(data.reload)
  const path = tripRoot(trip.id) + '/packing/'
  const write = (id: string, value: object | null, done?: () => void) => void mutation.run(signal => writeTravelResource(request, path + id, value, signal), done)
  const add = (event: FormEvent) => {
    event.preventDefault()
    if (name.trim()) write(crypto.randomUUID(), { name: name.trim() }, () => setName(''))
  }
  return <TripBox title={t('profile.tripPacking')} extra={data.items.length ? data.items.filter(item => item.packed).length + '/' + data.items.length : null}>
    {!data.items.length && !data.loading && !data.error && <p className="m-0 text-ui-label text-muted-foreground">{t('profile.tripPackingEmpty')}</p>}
    <ul className="m-0 grid min-w-0 list-none gap-1 p-0">
      {data.items.map(item => <li key={item.id} className="flex min-w-0 items-center gap-2">
        <label className="flex min-h-control-touch min-w-0 flex-1 items-center gap-2.5">
          <input type="checkbox" className="size-4.5 accent-primary" checked={item.packed} disabled={mutation.busy} onChange={event => write(item.id, { packed: event.target.checked })} />
          <span className={item.packed ? 'wrap-anywhere text-muted-foreground line-through' : 'wrap-anywhere'}>{item.name}</span>
        </label>
        <Button variant="ghost" size="icon" aria-label={t('common.clear') + ' ' + item.name} disabled={mutation.busy} onClick={() => write(item.id, null)}><X size={15} /></Button>
      </li>)}
    </ul>
    <form className="flex gap-2" onSubmit={add}>
      <Input className="h-control-touch min-w-0 flex-1" required maxLength={120} aria-label={t('profile.tripPackingAdd')} placeholder={t('profile.tripPackingAdd')} value={name} disabled={mutation.busy} onChange={event => setName(event.target.value)} />
      <Button type="submit" size="icon" aria-label={t('profile.tripAdd')} disabled={mutation.busy}><Plus /></Button>
    </form>
    {mutation.error && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    {(data.error || data.offline) && <PageState data={data} />}
  </TripBox>
}

export function TripCosts({ request, trip, username, people, past }: { request: ProfileRequest; trip: TravelTrip; username: string; people: number; past: boolean }) {
  const t = useUiTranslation(), locale = useUiLocale()
  const data = useTravelResources((signal, after) => readExpenses(request, trip.id, signal, after), undefined, 'resources', { username, key: 'trip-expenses:' + trip.id })
  const mutation = useTravelMutation(data.reload)
  const [name, setName] = useState(''), [amount, setAmount] = useState(''), [chosen, setChosen] = useState('')
  const [id, setId] = useState(() => crypto.randomUUID())
  const currency = chosen || data.items[0]?.currency || 'VND'
  const format = (code: string) => new Intl.NumberFormat(locale, { style: 'currency', currency: code })
  const scale = (code: string) => 10 ** (format(code).resolvedOptions().maximumFractionDigits ?? 2)
  const money = (minor: number, code: string) => format(code).format(minor / scale(code))
  const totals = new Map<string, number>()
  for (const item of data.items) totals.set(item.currency, (totals.get(item.currency) ?? 0) + item.amountMinor)
  const edit = (set: (value: string) => void) => (value: string) => { set(value); setId(crypto.randomUUID()) }
  const add = (event: FormEvent) => {
    event.preventDefault()
    const amountMinor = Math.round(Number(amount) * scale(currency))
    if (!name.trim() || !(amountMinor > 0)) return
    void mutation.run(signal => addExpense(request, trip.id, username, { id, name: name.trim(), amountMinor, currency, day: new Date().toLocaleDateString('sv') }, signal),
      () => { setName(''); setAmount(''); setId(crypto.randomUUID()) })
  }
  return <TripBox title={t(past ? 'profile.tripSpent' : 'profile.tripCosts')} extra={[...totals].map(([code, total]) => money(total, code)).join(' · ')}>
    {data.items.length > 0 && <ul className="m-0 grid min-w-0 list-none p-0">
      {data.items.map(item => <li key={item.id} className="flex min-w-0 items-center gap-2">
        <span className="min-w-0 flex-1 wrap-anywhere">{item.name}</span>
        <b className="text-ui-label">{money(item.amountMinor, item.currency)}</b>
        <Button variant="ghost" size="icon" aria-label={t('common.clear') + ' ' + item.name} disabled={mutation.busy} onClick={() => void mutation.run(signal => removeExpense(request, trip.id, item, signal))}><X size={15} /></Button>
      </li>)}
    </ul>}
    {people > 1 && [...totals].map(([code, total]) => <div key={code} className="flex justify-between border-0 border-t border-dashed border-border pt-2 text-ui-label">
      <span>{t('profile.tripPerPerson', { count: people })}</span><b>{money(Math.round(total / people), code)}</b>
    </div>)}
    {!data.items.length && !data.loading && !data.error && <p className="m-0 text-ui-label text-muted-foreground">{t('profile.tripCostsEmpty')}</p>}
    <form className="grid grid-cols-[minmax(0,1fr)_auto_auto] gap-2" onSubmit={add}>
      <Input className="col-span-3 h-control-touch min-w-0" required maxLength={120} aria-label={t('profile.tripCostName')} placeholder={t('profile.tripCostName')} value={name} disabled={mutation.busy} onChange={event => edit(setName)(event.target.value)} />
      <Input className="h-control-touch min-w-0" type="number" inputMode="decimal" required min="0" step="any" aria-label={t('profile.tripCostAmount')} placeholder={t('profile.tripCostAmount')} value={amount} disabled={mutation.busy} onChange={event => edit(setAmount)(event.target.value)} />
      <select className="min-h-control-touch rounded-ui-md border border-solid border-input bg-card px-2 text-ui-label! text-foreground" aria-label={t('profile.tripCurrency')} value={currency} disabled={mutation.busy} onChange={event => edit(setChosen)(event.target.value)}>
        {[...new Set([...currencies, currency])].map(code => <option key={code}>{code}</option>)}
      </select>
      <Button type="submit" size="icon" aria-label={t('profile.tripAdd')} disabled={mutation.busy}><Plus /></Button>
    </form>
    {mutation.error && <p role="alert">{t('profile.tripWriteFailed')}</p>}
    {(data.error || data.offline || data.cursor) && <PageState data={data} />}
  </TripBox>
}
