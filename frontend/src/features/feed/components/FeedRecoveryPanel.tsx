import { useEffect, useMemo, useRef, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useSession } from '../../../shared/context/SessionContext'
import { useApi } from '../../../shared/context/ApiContext'
import { useLatest } from '../../../shared/hooks/useLatest'
import { createBrowserFeedJournal, FEED_JOURNAL_MAX_AGE, type FeedJournalEntry } from '../../../shared/lib/feedCreateJournal'
import { createSessionMutationEngine } from '../../../shared/lib/mutationEngine'

type Props = {
  onConfirmed: (entry: FeedJournalEntry, response: unknown) => void
}

/** Explicit recovery only. Connectivity events refresh the list, never submit. */
export default function FeedRecoveryPanel({ onConfirmed }: Props) {
  const t = useUiTranslation()
  const { session, sessionRef } = useSession()
  const { apiFetch } = useApi()
  const accountId = session.user.id
  const sessionId = session.sessionId
  const visit = useMemo(() => ({ accountId, sessionId }), [accountId, sessionId])
  const latest = useLatest(visit)
  const alive = useRef(false)
  const action = useRef(false)
  const [engine] = useState(createSessionMutationEngine)
  const [rows, setRows] = useState<FeedJournalEntry[]>([])
  const [online, setOnline] = useState(true)
  const [busy, setBusy] = useState<string | null>(null)
  const [notice, setNotice] = useState<'confirmed' | 'error' | 'deferred' | 'storageUnavailable' | null>(null)
  const [clock, setClock] = useState(0)
  const replayEnabled = import.meta.env.VITE_FEED_CREATE_REPLAY === '1'

  const current = () => alive.current && latest.current === visit &&
    sessionRef.current?.user.id === accountId && sessionRef.current?.sessionId === sessionId
  const journal = () => createBrowserFeedJournal(accountId, sessionId, current)

  useEffect(() => {
    alive.current = true
    let active = true
    const isCurrent = () => active && latest.current === visit &&
      sessionRef.current?.user.id === visit.accountId && sessionRef.current?.sessionId === visit.sessionId
    function reload() {
      // Async boundary keeps effects free of synchronous state writes.
      queueMicrotask(() => {
        if (!isCurrent()) return
        setOnline(navigator.onLine !== false)
        setClock(Date.now())
        void (async () => {
          try {
            const entries = await createBrowserFeedJournal(visit.accountId, visit.sessionId, isCurrent).list()
            if (isCurrent()) setRows(entries)
          } catch {
            if (isCurrent()) setNotice('storageUnavailable')
          }
        })()
      })
    }
    reload()
    window.addEventListener('chatnet-feed-journal-change', reload)
    window.addEventListener('online', reload)
    window.addEventListener('offline', reload)
    window.addEventListener('focus', reload)
    const clockTimer = window.setInterval(() => {
      if (isCurrent()) setClock(Date.now())
    }, 30_000)
    return () => {
      window.clearInterval(clockTimer)
      active = false
      alive.current = false
      window.removeEventListener('chatnet-feed-journal-change', reload)
      window.removeEventListener('online', reload)
      window.removeEventListener('offline', reload)
      window.removeEventListener('focus', reload)
    }
  }, [visit, latest, sessionRef])

  async function refresh() {
    if (!current()) return
    setOnline(navigator.onLine !== false)
    try {
      const entries = await journal().list()
      if (current()) setRows(entries)
    } catch { if (current()) setNotice('storageUnavailable') }
  }

  async function recover(row: FeedJournalEntry) {
    if (action.current || !current() || !replayEnabled) return
    action.current = true
    setBusy(row.key)
    setNotice(null)
    try {
      const response = await engine.submitFeedRecovery(row.key, {
        accountId, sessionId, request: apiFetch, isCurrent: current,
        reconcile: async confirmed => {
          const value: unknown = await confirmed.json()
          if (!current()) throw new Error('Feed session changed')
          onConfirmed(row, value)
        },
      })
      if (!response.ok) throw new Error('Unconfirmed')
      if (current()) setNotice('confirmed')
    } catch (error) {
      if (current()) setNotice(error instanceof Error && error.message === 'Feed retry deferred' ? 'deferred' : 'error')
    } finally {
      action.current = false
      if (current()) {
        setBusy(null)
        await refresh()
      }
    }
  }

  async function discard(row: FeedJournalEntry) {
    if (action.current || !current() || !window.confirm(t('common.mutationRecovery.discardConfirm'))) return
    action.current = true
    setBusy(row.key)
    try {
      await journal().discardQueued(row.key)
      if (current()) setNotice(null)
    } catch { if (current()) setNotice('error') }
    finally {
      action.current = false
      if (current()) { setBusy(null); await refresh() }
    }
  }

  if (!rows.length && !notice) return null
  return (
    <section aria-label={t('common.mutationRecovery.title')} className="flex min-w-0 flex-col gap-3 border-y border-border bg-card p-4 app-desktop:rounded-xl app-desktop:border">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-ui-body font-semibold">{t('common.mutationRecovery.title')}</h2>
        <button type="button" className="rounded-ui-md border border-border px-3 py-1 text-sm" onClick={() => void refresh()}>{t('common.refresh')}</button>
      </div>
      {!online && <p className="text-sm text-muted-foreground">{t('common.offline')}</p>}
      {notice && <div role="status" className="text-sm text-muted-foreground">
        {t(`common.mutationRecovery.${notice}`)}
        {notice === 'confirmed' && <p>{t('common.mutationRecovery.checkDraft')}</p>}
      </div>}
      {rows.map(row => {
        const review = row.state === 'review' || row.attempts >= 8 || clock - row.createdAt > FEED_JOURNAL_MAX_AGE
        const state = review ? 'review' : row.state
        const label = row.path === '/api/stories' ? 'feed.createStory' : row.path === '/api/posts' ? 'feed.post' : 'feed.comment'
        return <div key={row.key} className="flex min-w-0 flex-col gap-2 border-t border-border-subtle pt-3">
          <div className="flex flex-wrap items-baseline gap-2">
            <span className="font-medium">{t(label)}</span>
            <span className="text-sm text-muted-foreground">{busy === row.key ? t('common.sending') : t(`common.mutationRecovery.${state}`)}</span>
            <time className="text-xs text-muted-foreground" dateTime={new Date(row.createdAt).toISOString()}>{new Date(row.createdAt).toLocaleString()}</time>
          </div>
          {review && <p className="text-sm text-muted-foreground">{t('common.mutationRecovery.checkDraft')}</p>}
          <div className="flex flex-wrap gap-2">
            {!review && replayEnabled && <button type="button" disabled={!online || busy !== null}
              className="rounded-ui-md border border-border px-3 py-1.5 text-sm disabled:opacity-50" onClick={() => void recover(row)}>{t('common.retry')}</button>}
            {row.attempts === 0 && <button type="button" disabled={busy !== null}
              className="rounded-ui-md border border-border px-3 py-1.5 text-sm disabled:opacity-50" onClick={() => void discard(row)}>{t('common.mutationRecovery.discard')}</button>}
          </div>
        </div>
      })}
    </section>
  )
}
