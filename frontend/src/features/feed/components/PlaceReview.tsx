import { useEffect, useState } from 'react'
import { MapPin, RefreshCw } from 'lucide-react'
import { Link } from 'react-router-dom'
import { placeUrl } from '@/shared/api/places'
import { useLatest } from '@/shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'

type Suggestion = {id:number; revision:number; placeId:string; name:string; note:string}
type Props = {request:ApiRequest; onForbidden:()=>void}
const path = '/api/feed/moderation/places'

export default function PlaceReview({request, onForbidden}: Props) {
  const t = useUiTranslation()
  const api = useLatest(request)
  const forbidden = useLatest(onForbidden)
  const [items,setItems] = useState<Suggestion[]>([])
  const [open,setOpen] = useState(false)
  const [version,setVersion] = useState(0)
  const [busy,setBusy] = useState(false)
  const [error,setError] = useState<'discover.placeFailure'|'discover.reviewConflict'|null>(null)

  function refresh() {
    setBusy(true)
    setError(null)
    setVersion(v => v+1)
  }
  useEffect(() => {
    if (!open) return
    const controller = new AbortController()
    const {signal} = controller
    async function load() {
      try {
        const res = await api.current(path, {signal, cache:'no-store'})
        if (signal.aborted) return
        if (res.status === 403) return forbidden.current()
        if (!res.ok) throw Error()
        const data: Suggestion[] = await res.json()
        if (!Array.isArray(data)) throw Error()
        if (!signal.aborted) setItems(data)
      } catch {
        if (!signal.aborted) setError('discover.placeFailure')
      } finally {
        if (!signal.aborted) setBusy(false)
      }
    }
    void load()
    return () => controller.abort()
  }, [open, version, api, forbidden])

  async function review(item:Suggestion, decision:'alias'|'verified'|'dismiss', alias?:string) {
    if (busy || (decision === 'alias' && !alias)) return
    setBusy(true)
    setError(null)
    try {
      const response = await request(path + '/' + item.id, {
        method:'PUT', headers:{'Content-Type':'application/json'},
        body:JSON.stringify({revision:item.revision, decision, alias}),
      })
      if (response.status === 403) return onForbidden()
      if (response.status === 409) setError('discover.reviewConflict')
      else if (!response.ok) throw Error()
      else {
        setItems(current => current.filter(row => row.id !== item.id))
        if (items.length === 1) return refresh()
      }
    } catch { setError('discover.placeFailure') }
    setBusy(false)
  }

  return <div className="mt-3 grid min-w-0 gap-3 border-t border-border pt-3">
    <div className="flex flex-wrap gap-2">
      <button type="button" aria-expanded={open} disabled={busy} onClick={() => {
        if (!open) refresh()
        else setItems([])
        setOpen(!open)
      }}>
        <MapPin size={16}/>{t('discover.placeReview')}
      </button>
      {open && <button type="button" disabled={busy} onClick={refresh}>
        <RefreshCw size={16}/>{t('common.refresh')}
      </button>}
    </div>
    {open && <>
      {busy && <p role="status">{t('common.loadingDots')}</p>}
      {error && <p role="alert" className="text-destructive">{t(error)}</p>}
      {!busy && !items.length && !error && <p>{t('discover.noSuggestions')}</p>}
      {items.map(item => <article key={item.id + '-' + item.revision}
        className="grid min-w-0 gap-2 rounded-xl border border-border bg-card p-3">
        <Link className="font-semibold text-primary hover:underline" to={placeUrl(item.placeId)}>{item.name}</Link>
        <p className="wrap-anywhere">{item.note}</p>
        <form className="flex flex-wrap gap-2" onSubmit={event => {
          event.preventDefault()
          const alias = String(new FormData(event.currentTarget).get('alias') ?? '').trim()
          void review(item, 'alias', alias)
        }}>
          <input name="alias" required pattern=".*\S.*" maxLength={80} disabled={busy} autoComplete="off"
            className="min-h-control-touch min-w-0 flex-1 basis-48 rounded-xl bg-muted px-3"
            aria-label={t('discover.placeAlias')} placeholder={t('discover.placeAlias')}/>
          <button type="submit" disabled={busy}>{t('discover.addAlias')}</button>
        </form>
        <div className="flex flex-wrap gap-2">
          <button type="button" disabled={busy} onClick={() => void review(item,'verified')}>{t('discover.verified')}</button>
          <button type="button" disabled={busy} onClick={() => void review(item,'dismiss')}>{t('discover.dismiss')}</button>
        </div>
      </article>)}
    </>}
  </div>
}
