import { useEffect, useRef, useState } from 'react'
import { Hash, Plus, X } from 'lucide-react'
import { suggestTopics, type Topic } from '../api/topicPreferences'
import { useApi } from '../../../shared/context/ApiContext'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'

const clean = (value: string) => value.trim().replace(/^[#\s]+/, '').trim().replace(/\s+/g, ' ')
const key = (value: string) => clean(value).toLowerCase()
const maxTopics = 5

export default function PostTopicPicker({ value: selected, onChange, disabled, showRequired }: { value: string[]; showRequired: boolean; onChange: (value: string[]) => void; disabled: boolean }) {
  const tr = useUiTranslation()
  const { apiFetch } = useApi()
  const requestRef = useLatest(apiFetch)
  const input = useRef<HTMLInputElement>(null)
  const [items, setItems] = useState<Topic[]>([])
  const [query, setQuery] = useState('')
  const [focused, setFocused] = useState(false)
  const [loading, setLoading] = useState(false)
  const active = !disabled && focused && selected.length < maxTopics
  const term = clean(query)
  useEffect(() => {
    if (!active) return
    const controller = new AbortController()
    const timer = window.setTimeout(async () => {
      setLoading(true)
      try {
        const data = await suggestTopics(requestRef.current, term, controller.signal)
        if (!controller.signal.aborted) setItems(data)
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
    onChange([...selected, normalized])
    if (term) setItems([])
    setLoading(false)
    setQuery('')
    input.current?.focus()
    setFocused(selected.length + 1 < maxTopics)
  }
  return <section className="post-topic-picker relative order-2 grid min-w-0 gap-1"
    onBlur={event => {
      if (!event.currentTarget.contains(event.relatedTarget)) { setFocused(false); setLoading(false) }
    }}
    onKeyDown={event => {
      if (event.key === 'Escape' && focused) {
        event.preventDefault()
        event.stopPropagation()
        input.current?.focus()
        setFocused(false)
      }
    }} aria-label={tr('feed.topicDestination')}>
    <div className="flex items-center justify-between text-ui-caption text-muted-foreground">
      <span>{tr('feed.topicDestination')}</span>
      <span>{tr('feed.topicSelectionCount', {count: selected.length})}</span>
    </div>
    {selected.length > 0 && <div className="flex min-w-0 flex-wrap gap-1">
      {selected.map(name => <span key={key(name)} className="inline-flex max-w-full items-center rounded-full bg-secondary pl-3 text-ui-label font-medium text-primary">
        <span className="min-w-0 wrap-anywhere last:pr-3"># {name}</span>
        {!disabled && <button type="button" className="grid size-9 shrink-0 place-items-center rounded-full border-0 bg-transparent text-inherit hover:bg-muted focus-visible:ring-2 focus-visible:ring-inset" aria-label={tr('feed.topicRemove', {name})} onClick={() => onChange(selected.filter(item => key(item) !== key(name)))}><X size={14} aria-hidden="true" /></button>}
      </span>)}
    </div>}
    {!disabled && selected.length < maxTopics && <>
      <div className="flex min-h-control-touch min-w-0 items-center gap-1 rounded-xl bg-muted px-2 focus-within:text-primary">
        <Hash size={18} className="shrink-0 text-primary" aria-hidden="true" />
        <input ref={input} className="post-composer-topic-input min-w-0 flex-1 border-0 bg-transparent p-1 text-base text-foreground shadow-none outline-none focus-visible:underline focus-visible:decoration-primary focus-visible:underline-offset-4" onClick={() => setFocused(true)} value={query} maxLength={80} aria-label={tr('feed.topicDestination')} placeholder={tr('feed.topicPlaceholder')} onFocus={() => setFocused(true)} onChange={event => { setItems([]); setQuery(event.target.value); setFocused(true) }} onKeyDown={event => {
          if (event.key === 'Enter' && !event.nativeEvent.isComposing) { event.preventDefault(); if (term) add(available.find(item => item.key === key(term))?.name ?? term) }
        }} />
        {query && <button type="button" className="grid size-9 shrink-0 place-items-center rounded-full border-0 bg-transparent text-inherit hover:bg-muted focus-visible:ring-2 focus-visible:ring-inset" onClick={() => { setQuery(''); setItems([]); input.current?.focus() }} aria-label={tr('common.close')}><X size={16} aria-hidden="true" /></button>}
        <button type="button" className="post-composer-add-topic min-h-control-touch shrink-0 border-0 bg-transparent px-2 text-ui-label font-semibold text-primary disabled:opacity-40" disabled={!term || Array.from(term).length > 80 || selected.some(name => key(name) === key(term))} onClick={() => add(available.find(item => item.key === key(term))?.name ?? term)}>{tr('feed.addTopicShort')}</button>
      </div>
      {focused && (available.length > 0 || canCreate || loading) && <div onMouseDown={event => event.preventDefault()} className="post-topic-suggestions absolute inset-x-0 bottom-full z-20 mb-1 flex max-h-28 min-w-0 flex-wrap gap-1 overflow-y-auto overscroll-contain rounded-xl border border-solid border-border bg-card p-1 shadow-md">
        {available.map(item => <button key={item.key} type="button" className="inline-flex min-h-control-touch min-w-0 max-w-full items-center gap-1 rounded-full border-0 bg-secondary px-3 text-left text-ui-label text-primary hover:underline [&>span]:wrap-anywhere [&>svg]:shrink-0 post-topic-suggestion" onClick={() => add(item.name)}><Hash size={14} aria-hidden="true" /><span>{item.name}</span></button>)}
        {canCreate && <button type="button" className="inline-flex min-h-control-touch min-w-0 max-w-full items-center gap-1 rounded-full border-0 bg-secondary px-3 text-left text-ui-label text-primary hover:underline [&>span]:wrap-anywhere [&>svg]:shrink-0 post-topic-suggestion post-topic-create" onClick={() => add(term)}><Plus size={14} aria-hidden="true" /><span>{tr('feed.topicCreate', {name: term})}</span></button>}
        {loading && <small className="px-2 py-1 text-ui-caption text-muted-foreground" role="status">{tr('common.loadingDots')}</small>}
      </div>}
    </>}
    {showRequired && <small role="status" className="text-ui-caption text-muted-foreground">{tr('feed.topicRequired')}</small>}
  </section>
}