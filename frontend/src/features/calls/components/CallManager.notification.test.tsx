// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import CallManager from './CallManager'

const mocks = vi.hoisted(() => ({
  getCurrentCalls: vi.fn(),
  createCall: vi.fn(), sdkLoaded: vi.fn(), roomLoaded: vi.fn(),
  supported: vi.fn(() => true), permission: vi.fn(async () => {}), roomRendered: vi.fn(),
  notify: vi.fn(),
  dismiss: vi.fn(),
}))
const sdkGate = vi.hoisted(() => {
  let release!: () => void
  let started!: () => void
  const pending = new Promise<void>(resolve => { release = resolve })
  const loading = new Promise<void>(resolve => { started = resolve })
  return { pending, release, loading, started }
})
vi.mock('livekit-client', async () => {
  mocks.sdkLoaded()
  sdkGate.started()
  await sdkGate.pending
  return { isE2EESupported: mocks.supported }
})
vi.mock('../../../platform/desktop', () => ({ isDesktopBuild: true }))
vi.mock('../../../platform/desktopMedia', () => ({ requireDesktopMedia: mocks.permission }))
vi.mock('../../notifications', () => ({ notifyDesktopCall: mocks.notify, dismissDesktopCall: mocks.dismiss }))
vi.mock('./IncomingCallDialog', () => ({ default: ({ acceptIncoming }: { acceptIncoming: () => void }) => <button data-testid="incoming" onClick={acceptIncoming}>Accept</button> }))
vi.mock('./SecureCallRoom', () => {
  mocks.roomLoaded()
  return { default: (props: { call: { id: string }; autoPublish: boolean }) => { mocks.roomRendered(props); return <p data-testid="room">{props.call.id}</p> } }
})
vi.mock('./CallHeaderActions', () => ({ default: () => null }))
vi.mock('../lib/calls', () => ({
  getCurrentCalls: mocks.getCurrentCalls, createCall: mocks.createCall, declineCall: vi.fn(),
}))

beforeEach(() => {
  vi.clearAllMocks()
  vi.useFakeTimers()
  vi.stubGlobal('isSecureContext', true)
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('EventSource', class { addEventListener() {} close() {} })
})
afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

it('notifies once per incoming call id, even when each poll returns a new object', async () => {
  let callId = 'call-1'
  mocks.getCurrentCalls.mockImplementation(async () => [
    { id: callId, conversationId: 7, incoming: true, joined: false, status: 'ringing', mediaType: 'audio' },
  ])
  const root = createRoot(document.createElement('div'))
  const poll = async () => {
    await act(async () => { window.dispatchEvent(new Event('focus')) })
    await act(async () => { vi.advanceTimersByTime(1) })
  }

  try {
    await act(async () => root.render(
      <CallManager request={vi.fn()} apiBase="" token="token" sessionId="session-1" userId={1}
        sourceLanguage="vi" targetLanguage="en" conversations={[]} />,
    ))
    await act(async () => { vi.advanceTimersByTime(1) })
    expect(mocks.notify).toHaveBeenCalledTimes(1)

    const requests = mocks.getCurrentCalls.mock.calls.length
    await poll()
    await poll()
    expect(mocks.getCurrentCalls.mock.calls.length).toBeGreaterThan(requests)
    expect(mocks.notify).toHaveBeenCalledTimes(1)
    expect(mocks.dismiss).not.toHaveBeenCalled()

    callId = 'call-2'
    await poll()
    await act(async () => { vi.advanceTimersByTime(1) })
    expect(mocks.dismiss).toHaveBeenCalledWith('session-1', 'call-1')
    expect(mocks.notify).toHaveBeenCalledTimes(2)
    expect(mocks.notify.mock.calls[1]?.[1]).toMatchObject({ id: 'call-2' })
  } finally {
    await act(async () => root.unmount())
  }
  expect(mocks.dismiss).toHaveBeenCalledWith('session-1', 'call-2')
  expect(mocks.sdkLoaded).not.toHaveBeenCalled()
  expect(mocks.roomLoaded).not.toHaveBeenCalled()
})

it('defers media until a call, avoids stale or duplicate launches, and checks E2EE before creating or joining', async () => {
  mocks.getCurrentCalls.mockResolvedValue([])
  const props = { request: vi.fn(), apiBase: '', token: 'token', sessionId: 'session-1', userId: 1,
    sourceLanguage: 'vi', targetLanguage: 'en', conversations: [] }
  const host = document.createElement('div')
  let root = createRoot(host)
  const start = () => window.dispatchEvent(new CustomEvent('chatnet:start-call', { detail: { conversationId: 7, mediaType: 'audio' } }))
  const settle = async () => { await act(async () => { await vi.dynamicImportSettled() }); await act(async () => {}) }
  await act(async () => root.render(<CallManager {...props} />))
  await act(async () => { start(); start() })
  await sdkGate.loading
  expect(mocks.createCall).not.toHaveBeenCalled()
  expect(mocks.permission).not.toHaveBeenCalled()
  expect(mocks.roomLoaded).not.toHaveBeenCalled()
  await act(async () => root.unmount())
  await act(async () => { sdkGate.release(); await vi.dynamicImportSettled() })
  expect(mocks.createCall).not.toHaveBeenCalled()
  expect(mocks.permission).not.toHaveBeenCalled()
  root = createRoot(host)
  try {
    await act(async () => root.render(<CallManager {...props} sessionId="session-2" />))
    mocks.supported.mockReturnValue(false)
    await act(async () => start())
    await settle()
    expect(host.querySelector('[role=alert]')).not.toBeNull()
    expect(mocks.createCall).not.toHaveBeenCalled()
    expect(mocks.permission).not.toHaveBeenCalled()
    mocks.supported.mockImplementationOnce(() => { throw new Error('private SDK error') })
    await act(async () => start())
    await settle()
    expect(host.textContent).not.toContain('private SDK error')
    expect(mocks.createCall).not.toHaveBeenCalled()
    mocks.supported.mockReturnValue(true)
    const call = { id: 'call-new', conversationId: 7, createdBy: 1, mediaType: 'audio', status: 'ringing' }
    mocks.createCall.mockResolvedValue(call)
    await act(async () => { start(); start() })
    await settle()
    expect(mocks.createCall).toHaveBeenCalledExactlyOnceWith(expect.any(Function), 7, 'audio')
    expect(mocks.roomLoaded).toHaveBeenCalledTimes(1)
    expect(mocks.permission).toHaveBeenCalledExactlyOnceWith('microphone')
    expect(host.querySelector('[data-testid=room]')?.textContent).toBe('call-new')
    expect(mocks.roomRendered.mock.lastCall?.[0]).toMatchObject({ autoPublish: true })
  } finally { await act(async () => root.unmount()) }

  const incoming = { id: 'incoming-new', conversationId: 7, createdBy: 2, mediaType: 'audio', status: 'ringing', configured: true, incoming: true, joined: false }
  mocks.getCurrentCalls.mockResolvedValue([incoming])
  root = createRoot(host)
  try {
    await act(async () => root.render(<CallManager {...props} sessionId="session-3" />))
    expect(host.querySelector('[data-testid=incoming]')).not.toBeNull()
    await act(async () => host.querySelector<HTMLButtonElement>('[data-testid=incoming]')?.click())
    await settle()
    expect(host.querySelector('[data-testid=room]')?.textContent).toBe('incoming-new')
    expect(mocks.createCall).toHaveBeenCalledTimes(1)
    expect(mocks.roomRendered.mock.lastCall?.[0]).toMatchObject({ autoPublish: true })
  } finally { await act(async () => root.unmount()) }

  mocks.getCurrentCalls.mockResolvedValue([{ ...incoming, id: 'restored', joined: true, incoming: false }])
  root = createRoot(host)
  try {
    await act(async () => root.render(<CallManager {...props} sessionId="session-4" />))
    await settle()
    expect(host.querySelector('[data-testid=room]')?.textContent).toBe('restored')
    expect(mocks.roomRendered.mock.lastCall?.[0]).toMatchObject({ autoPublish: false })
  } finally { await act(async () => root.unmount()) }
})

it('uses the shared realtime stream: no own EventSource, ringing and ended arrive as window events', async () => {
  const sources = vi.fn()
  vi.stubGlobal('EventSource', class { constructor() { sources() } addEventListener() {} close() {} })
  let calls: unknown[] = []
  mocks.getCurrentCalls.mockImplementation(async () => calls)
  const emit = (sessionId: string, payload: object) => act(async () => {
    window.dispatchEvent(new CustomEvent('chatnet:realtime-update', { detail: { sessionId, data: JSON.stringify(payload) } }))
  })
  const host = document.createElement('div')
  const root = createRoot(host)
  try {
    await act(async () => root.render(
      <CallManager request={vi.fn()} apiBase="" token="token" sessionId="session-1" userId={1}
        sourceLanguage="vi" targetLanguage="en" conversations={[]} />,
    ))
    expect(sources).not.toHaveBeenCalled()
    expect(host.querySelector('[data-testid=incoming]')).toBeNull()

    calls = [{ id: 'call-9', conversationId: 7, incoming: true, joined: false, status: 'ringing', mediaType: 'audio', configured: true }]
    await emit('other-session', { type: 'call.created', callId: 'call-9' })
    expect(host.querySelector('[data-testid=incoming]')).toBeNull()
    await emit('session-1', { type: 'call.created', callId: 'call-9' })
    expect(host.querySelector('[data-testid=incoming]')).not.toBeNull()

    calls = []
    await emit('session-1', { type: 'call.ended', callId: 'call-9' })
    expect(host.querySelector('[data-testid=incoming]')).toBeNull()
    expect(sources).not.toHaveBeenCalled()
  } finally {
    await act(async () => root.unmount())
  }
})
