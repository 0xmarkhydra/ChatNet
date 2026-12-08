import '../styles/post-extras.css'
import { useEffect, useState } from 'react'
import { Hash, Plus, UserRound, X } from 'lucide-react'
import { useApi } from '../../../shared/context/ApiContext'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'

type Topic = { key: string; name: string; postCount: number; authorCount: number }
const clean = (value: string) => value.trim().replace(/^#+\s*/, '').trim().replace(/\s+/g, ' ')
const key = (value: string) => clean(value).toLowerCase()
const maxTopics = 5

export default function PostTopicPicker({ value, onChange, disabled }: { value: string[] | null; onChange: (value: string[] | null) => void; disabled: boolean }) {
  const tr = useUiTranslation()
  const { apiFetch } = useApi()
  const requestRef = useLatest(apiFetch)
  const [items, setItems] = useState<Topic[]>([])
  const [query, setQuery] = useState('')
  const [focused, setFocused] = useState(false)
  const [loading, setLoading] = useState(false)
  const selected = value ?? []
  const active = value !== null && !disabled && focused && selected.length < maxTopics
  const term = clean(query)
  useEffect(() => {
    if (!active) return
    const controller = new AbortController()
    const timer = window.setTimeout(async () => {
      setLoading(true)
      try {
        const response = await requestRef.current('/api/feed/topics?suggest=1&limit=10&q=' + encodeURIComponent(term), { signal: controller.signal, cache: 'no-store' })
        if (response.ok) { const data = await response.json(); if (!controller.signal.aborted) setItems(data) }
      } catch { /* Free text remains usable if suggestions are unavailable. */ }
      finally { if (!controller.signal.aborted) setLoading(false) }
    }, 300)
    return () => { window.clearTimeout(timer); controller.abort() }
  }, [term, active, requestRef])
  const available = items.filter(item => !selected.some(name => key(name) === item.key))
  const canCreate = !!term && Array.from(term).length <= 80 && !selected.some(name => key(name) === key(term)) && !available.some(item => item.key === key(term))
  function add(name: string) {
    const normalized = clean(name)
    if (disabled || !normalized || selected.length >= maxTopics || Array.from(normalized).length > 80 || selected.some(item => key(item) === key(normalized))) return
    onChange([...selected, normalized]); if (term) setItems([]); setQuery(''); setFocused(true)
  }
  return <div className="grid min-w-0 gap-2 px-2 py-2">
    <span className="text-xs font-semibold text-muted-foreground">{tr('feed.postDestination')}</span>
    <div className="flex flex-wrap gap-2">
      <button type="button" disabled={disabled} aria-pressed={value === null} onClick={() => { onChange(null); setQuery(''); setItems([]); setFocused(false) }} className={'inline-flex min-h-9 items-center gap-2 rounded-full border px-3 text-sm ' + (value === null ? 'border-primary bg-secondary text-primary' : 'border-border bg-card')}><UserRound size={16} />{tr('feed.personalDestination')}</button>
      <button type="button" disabled={disabled} aria-pressed={value !== null} onClick={() => { if (value === null) onChange([]); setFocused(true) }} className={'inline-flex min-h-9 items-center gap-2 rounded-full border px-3 text-sm ' + (value !== null ? 'border-primary bg-secondary text-primary' : 'border-border bg-card')}><Hash size={16} />{tr('feed.topicDestination')}</button>
    </div>
    {value !== null && <div className="grid gap-2">
      <div className="flex flex-wrap gap-2">
        {selected.map(name => <span key={key(name)} className="inline-flex max-w-full items-center gap-1 rounded-full border border-primary bg-secondary px-3 py-1 text-sm text-primary"><span className="wrap-anywhere"># {name}</span>{!disabled && <button type="button" className="inline-flex shrink-0 items-center rounded-full p-1" aria-label={tr('feed.topicRemove', {name})} onClick={() => onChange(selected.filter(item => key(item) !== key(name)))}><X size={14} /></button>}</span>)}
      </div>
      {!disabled && selected.length < maxTopics && <>
        <label className="flex min-w-0 items-center gap-2 rounded-xl border border-border bg-card px-3 py-2 focus-within:border-primary">
          <Hash size={18} className="shrink-0 text-primary" />
          <input className="post-topic-search-input min-w-0 flex-1" value={query} maxLength={80} aria-label={tr('feed.topicDestination')} placeholder={tr('feed.topicPlaceholder')} onFocus={() => setFocused(true)} onChange={event => { setItems([]); setQuery(event.target.value) }} onKeyDown={event => { if (event.key === 'Enter' && !event.nativeEvent.isComposing) { event.preventDefault(); if (term) add(available.find(item => item.key === key(term))?.name ?? term) } }} />
          {query && <button type="button" className="inline-flex rounded-full p-1" onClick={() => { setQuery(''); setItems([]) }} aria-label={tr('common.close')}><X size={16} /></button>}
        </label>
        {focused && (available.length > 0 || canCreate || loading) && <div className="max-h-52 overflow-y-auto rounded-xl border border-border bg-card p-1">
          {available.map(item => <button key={item.key} type="button" className="flex w-full min-w-0 items-center gap-2 rounded-lg px-3 py-2 text-left text-sm hover:bg-muted" onClick={() => add(item.name)}><Hash size={16} className="shrink-0 text-primary" /><span className="flex-1 wrap-anywhere">{item.name}</span><Plus size={16} /></button>)}
          {canCreate && <button type="button" className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-left text-sm text-primary hover:bg-muted" onClick={() => add(term)}><Plus size={16} />{tr('feed.topicCreate', {name: term})}</button>}
          {loading && <small className="block px-3 py-2 text-muted-foreground">{tr('common.loadingDots')}</small>}
        </div>}
      </>}
      <small className="text-muted-foreground">{tr('feed.topicSelectionCount', {count: selected.length})} · {tr('feed.topicHint')}</small>
    </div>}
  </div>
}
