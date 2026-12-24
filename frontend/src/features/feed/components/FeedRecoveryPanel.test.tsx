// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import FeedRecoveryPanel from './FeedRecoveryPanel'
import type { FeedJournalEntry } from '../../../shared/lib/feedCreateJournal'

const fixture = vi.hoisted(() => ({
  session: { sessionId: 'session-a', user: { id: 7 } },
  sessionRef: { current: { sessionId: 'session-a', user: { id: 7 } } },
  request: vi.fn(),
  list: vi.fn(),
  submit: vi.fn(),
  discardQueued: vi.fn(),
}))
vi.mock('@/shared/i18n/locale', () => ({ useUiTranslation: () => (key: string) => key }))
vi.mock('../../../shared/context/SessionContext', () => ({
  useSession: () => ({ session: fixture.session, sessionRef: fixture.sessionRef }),
}))
vi.mock('../../../shared/context/ApiContext', () => ({ useApi: () => ({ apiFetch: fixture.request }) }))
vi.mock('../../../shared/lib/feedCreateJournal', () => ({
  FEED_JOURNAL_MAX_AGE: 86400000,
  createBrowserFeedJournal: () => ({ list: fixture.list, submit: fixture.submit, discardQueued: fixture.discardQueued }),
}))

let root: Root
let container: HTMLDivElement
let row: FeedJournalEntry
const buttons = () => Array.from(container.querySelectorAll('button'))
const button = (label: string) => buttons().find(item => item.textContent === label)

beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubEnv('VITE_FEED_CREATE_REPLAY', '1')
  vi.resetAllMocks()
  fixture.sessionRef.current = fixture.session
  row = {
    key: 'intent_aaaaaaaaaaaaaaaaaaaa', path: '/api/posts', body: '{"content":"draft"}',
    state: 'unconfirmed', attempts: 1, nextAttemptAt: 0, createdAt: Date.now(),
  }
  fixture.list.mockResolvedValue([row])
  container = document.createElement('div')
  document.body.append(container)
  root = createRoot(container)
})
afterEach(async () => {
  await act(async () => root.unmount())
  container.remove()
  vi.unstubAllGlobals()
  vi.unstubAllEnvs()
})

it('lists unresolved writes but never sends on mount, focus or reconnect', async () => {
  await act(async () => root.render(<FeedRecoveryPanel onConfirmed={vi.fn()} />))
  expect(container.textContent).toContain('common.mutationRecovery.unconfirmed')
  expect(button('common.retry')).toBeDefined()
  await act(async () => {
    window.dispatchEvent(new Event('online'))
    window.dispatchEvent(new Event('focus'))
  })
  expect(fixture.submit).not.toHaveBeenCalled()
  expect(fixture.request).not.toHaveBeenCalled()
})

it('only reconciles the stored intent after an explicit click and validated acknowledgement', async () => {
  const onConfirmed = vi.fn()
  fixture.submit.mockImplementation(async (_key, _request, reconcile) => {
    expect(_key).toBe(row.key)
    const response = Response.json({ id: 42 }, { status: 201 })
    await reconcile(response.clone())
    fixture.list.mockResolvedValue([])
    return response
  })
  await act(async () => root.render(<FeedRecoveryPanel onConfirmed={onConfirmed} />))
  await act(async () => button('common.retry')?.click())
  expect(fixture.submit).toHaveBeenCalledOnce()
  expect(onConfirmed).toHaveBeenCalledExactlyOnceWith(row, { id: 42 })
  expect(container.textContent).toContain('common.mutationRecovery.confirmed')
  expect(button('common.retry')).toBeUndefined()
})

it('does not expose a retry or discard action for an entry requiring review', async () => {
  fixture.list.mockResolvedValue([{ ...row, state: 'review' }])
  await act(async () => root.render(<FeedRecoveryPanel onConfirmed={vi.fn()} />))
  expect(container.textContent).toContain('common.mutationRecovery.review')
  expect(button('common.retry')).toBeUndefined()
  expect(button('common.mutationRecovery.discard')).toBeUndefined()
})

it('does not reconcile an acknowledgement that arrives after switching account', async () => {
  const onConfirmed = vi.fn()
  fixture.submit.mockImplementation(async (_key, _request, reconcile) => {
    fixture.sessionRef.current = { sessionId: 'session-b', user: { id: 8 } }
    const response = Response.json({ id: 42 }, { status: 201 })
    await reconcile(response.clone())
    return response
  })
  await act(async () => root.render(<FeedRecoveryPanel onConfirmed={onConfirmed} />))
  await act(async () => button('common.retry')?.click())
  expect(fixture.submit).toHaveBeenCalledOnce()
  expect(onConfirmed).not.toHaveBeenCalled()
})

it('blocks recovery offline and waits for an explicit click after reconnect', async () => {
  const online = vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(false)
  try {
    await act(async () => root.render(<FeedRecoveryPanel onConfirmed={vi.fn()} />))
    expect(button('common.retry')?.disabled).toBe(true)
    await act(async () => button('common.retry')?.click())
    online.mockReturnValue(true)
    await act(async () => window.dispatchEvent(new Event('online')))
    expect(button('common.retry')?.disabled).toBe(false)
    expect(fixture.submit).not.toHaveBeenCalled()
  } finally { online.mockRestore() }
})

it('submits once for concurrent clicks and retains an unconfirmed row on transport failure', async () => {
  const onConfirmed = vi.fn()
  let reject!: (error: Error) => void
  fixture.submit.mockImplementation(() => new Promise<Response>((_, fail) => { reject = fail }))
  await act(async () => root.render(<FeedRecoveryPanel onConfirmed={onConfirmed} />))
  await act(async () => {
    button('common.retry')?.click()
    button('common.retry')?.click()
  })
  expect(fixture.submit).toHaveBeenCalledOnce()
  expect(button('common.retry')?.disabled).toBe(true)
  await act(async () => reject(new TypeError('lost ACK')))
  expect(onConfirmed).not.toHaveBeenCalled()
  expect(container.textContent).toContain('common.mutationRecovery.error')
  expect(container.textContent).toContain('common.mutationRecovery.unconfirmed')
  expect(button('common.retry')?.disabled).toBe(false)
  expect(fixture.submit).toHaveBeenCalledOnce()
})
