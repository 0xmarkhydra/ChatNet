import { requestInterests, saveInterests } from '../api/topicPreferences'
import { useEffect, useRef, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { useLatest } from '@/shared/hooks/useLatest'

type Choice = { key: string; name: string; category: string; preference: string }

const collapsedCount = 8

export default function TopicOnboarding({request}: {request: ApiRequest}) {
  const tr = useUiTranslation()
  const requestRef = useLatest(request)
  const [choices, setChoices] = useState<Choice[]>([])
  const [selected, setSelected] = useState<string[]>([])
  const [completed, setCompleted] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const [expanded, setExpanded] = useState(false)
  const flight = useRef(false)
  const alive = useRef(true)

  useEffect(() => {
    alive.current = true
    const controller = new AbortController()
    void (async () => {
      try {
        const response = await requestInterests(requestRef.current, controller.signal)
        if (!response.ok) return
        const data = await response.json() as {completed: boolean; choices: Choice[]}
        if (controller.signal.aborted || !Array.isArray(data.choices)) return
        setCompleted(data.completed)
        setChoices(data.choices.filter(choice => choice.preference !== 'mute'))
      } catch { /* Optional onboarding must not block Feed. */ }
    })()
    return () => { alive.current = false; controller.abort() }
  }, [requestRef])

  async function finish(skip: boolean) {
    if (flight.current) return
    flight.current = true; setBusy(true); setError(false)
    try {
      const response = await saveInterests(requestRef.current, skip ? [] : selected)
      if (!response.ok) throw Error('Cannot save interests')
      if (!alive.current) return
      setCompleted(true)
      if (!skip) window.dispatchEvent(new Event('sovo:topic-preferences-changed'))
    } catch { if (alive.current) setError(true) }
    finally { flight.current = false; if (alive.current) setBusy(false) }
  }

  if (completed || !choices.length) return null
  const isActive = (choice: Choice) => selected.includes(choice.key) || choice.preference === 'follow'
  const visible = expanded ? choices : choices.filter((choice, index) => index < collapsedCount || isActive(choice))
  const hiddenCount = choices.length - visible.length
  return <section className="grid min-w-0 gap-2 border-b border-border bg-card px-4 py-3">
    <div className="flex items-start justify-between gap-3">
      <div className="min-w-0"><h2 className="m-0 text-sm font-semibold">{tr('feed.interestTitle')}</h2><p className="m-0 text-xs text-muted-foreground">{tr('feed.interestHint')}</p></div>
      <button type="button" disabled={busy} className="shrink-0 rounded-lg border-0 bg-transparent px-2 py-1 text-xs text-muted-foreground hover:text-foreground" onClick={() => void finish(true)}><span className="text-xs">{tr('feed.interestSkip')}</span></button>
    </div>
    <div className="flex flex-wrap items-center gap-1.5">{visible.map(choice => {
      const active = isActive(choice)
      return <button key={choice.key} type="button" aria-pressed={active} disabled={busy || choice.preference === 'follow' || (!active && selected.length >= 12)} className={`rounded-full border px-2.5 py-1 text-xs ${active ? 'border-primary bg-secondary text-primary' : 'border-border bg-transparent hover:bg-secondary'}`} onClick={() => setSelected(old => active ? old.filter(key => key !== choice.key) : [...old, choice.key])}><span className="text-xs">{choice.name}</span></button>
    })}
      {(expanded || hiddenCount > 0) && <button type="button" aria-expanded={expanded} className="rounded-full border-0 bg-transparent px-2 py-1 text-xs font-medium text-primary" onClick={() => setExpanded(value => !value)}><span className="text-xs font-medium">{expanded ? tr('common.collapse') : `${tr('common.seeMore')} (${hiddenCount})`}</span></button>}
      {selected.length > 0 && <button type="button" disabled={busy} className="ml-auto rounded-lg border-0 bg-primary px-3 py-1.5 text-xs font-medium text-primary-foreground disabled:opacity-60" onClick={() => void finish(false)}><span className="text-xs font-medium">{tr('feed.interestSave')} ({selected.length})</span></button>}
    </div>
    {error && <p role="alert" className="m-0 text-sm text-destructive">{tr('feed.interestError')}</p>}
  </section>
}
