import { useEffect, useState } from 'react'
import { MapPin } from 'lucide-react'
import { requestPlaces, type Place, type PlaceLabel } from '@/shared/api/places'
import { useApi } from '@/shared/context/ApiContext'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'

export default function PlaceSuggestions({query, disabled, onSelect}: {
  query: string; disabled: boolean; onSelect: (place: PlaceLabel) => void
}) {
  const t = useUiTranslation()
  const request = useLatest(useApi().apiFetch)
  const [items, setItems] = useState<Place[]>([])
  useEffect(() => {
    if (disabled || query.trim().length > 100) return
    const controller = new AbortController()
    const timer = window.setTimeout(async () => {
      try {
        const results = await requestPlaces(request.current, query, controller.signal, 5)
        if (!controller.signal.aborted) setItems(results)
      } catch { /* Manual check-in stays available. */ }
    }, 250)
    return () => { controller.abort(); window.clearTimeout(timer) }
  }, [query, disabled, request])
  if (!items.length) return null
  return <div className="grid min-w-0 gap-1">
    <small className="text-[0.6875rem] leading-[1.35] text-muted-foreground">{t('discover.placeTip')}</small>
    <div className="flex min-w-0 gap-2 overflow-x-auto pb-1">
      {items.map(({id, name, province}) => <button type="button" key={id} disabled={disabled}
        className="inline-flex min-h-control-touch shrink-0 items-center gap-1 rounded-xl bg-secondary px-3 text-sm text-primary hover:underline"
        onClick={() => onSelect({id, name})}>
        <MapPin size={15} aria-hidden="true" />{name}{province !== name && <span className="text-muted-foreground"> · {province}</span>}
      </button>)}
    </div>
  </div>
}
