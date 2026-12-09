// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { Session } from '../../../shared/types/session'
import { usePushController } from './usePushController'

const { config, setup, enable, sync } = vi.hoisted(() => ({
  config: vi.fn(), setup: vi.fn(), enable: vi.fn(), sync: vi.fn(),
}))
vi.mock('../api/push', () => ({
  requestPushConfig: config, syncPushSubscription: sync, requestPushTest: vi.fn(),
}))
vi.mock('../lib/onesignal', () => ({
  setupOneSignal: setup, enableOneSignalPush: enable,
  disableOneSignalPush: vi.fn(), isPushDisabled: () => false,
}))
vi.mock('../lib/incomingSound', () => ({ persistMessageSoundEnabled: vi.fn() }))

it('owns the prompt, opt-in and cleanup without requesting consent on initialization', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const session: Session = {
    token: 'test', sessionId: 'session',
    user: { id: 1, email: 'a@test.invalid', username: 'a', displayName: 'A' },
  }
  const options = {
    session, apiFetch: vi.fn(), installPrompt: null, isStandalone: true,
    messageSound: { current: null }, messageSoundEnabledRef: { current: true },
    setInstallPrompt: vi.fn(), setMessageSoundEnabled: vi.fn(), setNotice: vi.fn(),
  }
  config.mockResolvedValue(Response.json({ configured: true, appId: 'test-app' }))
  setup.mockResolvedValue({ optedIn: false, supported: true, permission: 'default' })
  enable.mockResolvedValue({ optedIn: true, supported: true, permission: 'granted', subscriptionId: 'device-1' })
  sync.mockResolvedValue(new Response(null, { status: 204 }))
  let controller!: ReturnType<typeof usePushController>
  function Probe() {
    controller = usePushController(options)
    return null
  }
  try {
    await act(async () => root.render(<Probe />))
    expect(controller.showPushPrompt).toBe(true)
    expect(controller.pushEnabled).toBe(false)
    expect(enable).not.toHaveBeenCalled()
    expect(sync).not.toHaveBeenCalled()
    await act(async () => controller.dismissPushPrompt())
    expect(controller.showPushPrompt).toBe(false)
    await act(async () => { await controller.togglePush() })
    expect(controller.pushEnabled).toBe(true)
    expect(controller.pushBusy).toBe(false)
    expect(controller.showPushPrompt).toBe(false)
    expect(sync).toHaveBeenCalledOnce()
    expect(sync).toHaveBeenCalledWith(options.apiFetch, 'device-1', true)
    expect(setup).toHaveBeenCalledOnce()
  } finally {
    await act(async () => root.unmount())
    vi.unstubAllGlobals()
  }
  expect((setup.mock.calls[0]?.[2] as AbortSignal | undefined)?.aborted).toBe(true)
  vi.clearAllMocks()
})