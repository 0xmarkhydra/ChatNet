import { useEffect, useState, type FormEvent, type ReactNode } from 'react'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelTrip } from '../api/travelPassport'
import { themePlaces } from '../utils/placeSuggestions'

type Props = {
  draft: TravelTrip
  provinces: string[]
  disabled: boolean
  submitDisabled: boolean
  cover: ReactNode
  onChange: (trip: TravelTrip) => void
  onSubmit: (event: FormEvent) => void
}

const label = 'grid min-w-0 gap-1.5 text-ui-label font-semibold'
const addDays = (day: string, days: number) => day ? new Date(Date.parse(day) + days * 86_400_000).toISOString().slice(0, 10) : undefined

export default function TripCreateForm({ draft, provinces, disabled, submitDisabled, cover, onChange, onSubmit }: Props) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [codes, setCodes] = useState<string[]>([])
  useEffect(() => {
    let live = true
    void import('../assets/travel-boundaries.json').then(({ default: boundaries }) => {
      if (live) setCodes(boundaries.world.map(item => item.code).filter(code => /^[A-Z]{2}$/.test(code) && code !== 'VN'))
    })
    return () => { live = false }
  }, [])
  const names = new Intl.DisplayNames([locale], { type: 'region' })
  const home = [...new Set([...themePlaces('all', 1).map(place => place.name), ...provinces])].sort((a, b) => a.localeCompare(b, 'vi'))
  const abroad = codes.map(code => names.of(code) ?? code).sort((a, b) => a.localeCompare(b, locale))
  const option = (name: string) => <option key={name} value={name}>{name}</option>
  return <form onSubmit={onSubmit} className="grid min-w-0 gap-3.5">
    {cover}
    <label className={label}>{t('profile.tripWhere')}
      <select className="min-h-control-touch w-full min-w-0 rounded-ui-md border border-solid border-input bg-card px-3 text-ui-body text-foreground focus-visible:outline-2 focus-visible:outline-ring" required value={draft.destination} disabled={disabled} onChange={event => onChange({ ...draft, destination: event.target.value })}>
        {!home.includes(draft.destination) && !abroad.includes(draft.destination) && option(draft.destination)}
        <optgroup label={t('profile.travelMapVietnam')}>{home.map(option)}</optgroup>
        {abroad.length > 0 && <optgroup label={t('profile.travelAbroad')}>{abroad.map(option)}</optgroup>}
      </select>
    </label>
    <label className={label}>{t('profile.tripNameOptional')}<Input className="h-control-touch" value={draft.title} maxLength={120} disabled={disabled} onChange={event => onChange({ ...draft, title: event.target.value })} /></label>
    <div className="grid grid-cols-2 gap-2.5">
      <label className={label}>{t('profile.tripGo')}<Input type="date" className="h-control-touch" required min="1900-01-01" max="2100-12-31" value={draft.startDate} disabled={disabled} onChange={event => onChange({ ...draft, startDate: event.target.value })} /></label>
      <label className={label}>{t('profile.tripReturn')}<Input type="date" className="h-control-touch" required min={draft.startDate || '1900-01-01'} max={addDays(draft.startDate, 29) ?? '2100-12-31'} value={draft.endDate} disabled={disabled} onChange={event => onChange({ ...draft, endDate: event.target.value })} /></label>
    </div>
    <Button type="submit" size="lg" className="w-full" disabled={submitDisabled}>{t('profile.tripCreate')}</Button>
  </form>
}
