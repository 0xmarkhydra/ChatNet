import { requestInterests, saveInterests } from '../api/topicPreferences'
import { useEffect, useRef, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { useLatest } from '@/shared/hooks/useLatest'

type Choice = { key: string; name: string; category: string; preference: string }

export default function TopicOnboarding({request}: {request: ApiRequest}) {
  const tr = useUiTranslation()
  const requestRef = useLatest(request)
  const [choices, setChoices] = useState<Choice[]>([])
  const [selected, setSelected] = useState<string[]>([])
  const [completed, setCompleted] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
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
  return <section className="grid min-w-0 gap-3 border-b border-border bg-card p-4">
    <div><h2 className="text-base font-semibold">{tr('feed.interestTitle')}</h2><p className="text-sm text-muted-foreground">{tr('feed.interestHint')}</p></div>
    <div className="flex flex-wrap gap-2">{choices.map(choice => {
      const active = selected.includes(choice.key) || choice.preference === 'follow'
      return <button key={choice.key} type="button" aria-pressed={active} disabled={busy || choice.preference === 'follow' || (!active && selected.length >= 12)} className={`rounded-full border px-3 py-1.5 text-sm ${active ? 'border-primary bg-secondary text-primary' : 'border-border'}`} onClick={() => setSelected(old => active ? old.filter(key => key !== choice.key) : [...old, choice.key])}>{choice.name}</button>
    })}</div>
    <div className="flex flex-wrap gap-2">
      <button type="button" disabled={busy || !selected.length} className="rounded-lg bg-primary px-3 py-2 text-sm font-medium text-primary-foreground disabled:opacity-60" onClick={() => void finish(false)}>{tr('feed.interestSave')}</button>
      <button type="button" disabled={busy} className="rounded-lg border border-border px-3 py-2 text-sm" onClick={() => void finish(true)}>{tr('feed.interestSkip')}</button>
    </div>
    {error && <p role="alert" className="text-sm text-destructive">{tr('feed.interestError')}</p>}
  </section>
}