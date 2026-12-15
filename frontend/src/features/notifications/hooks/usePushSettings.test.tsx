// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import type { InstallPromptEvent } from '../../pwa'
import type { Session } from '../../../shared/types/session'
import { usePushSettings, type UsePushSettingsDeps } from './usePushSettings'

const { sendTest, enable, sync } = vi.hoisted(() => ({
  sendTest: vi.fn(),
  enable: vi.fn(),
  sync: vi.fn(),
}))

vi.mock('../api/push', () => ({
  requestPushTest: (...args: unknown[]) => sendTest(...args),
  syncPushSubscription: (...args: unknown[]) => sync(...args),
}))
vi.mock('../lib/onesignal', () => ({
  enableOneSignalPush: (...args: unknown[]) => enable(...args),
  disableOneSignalPush: vi.fn(),
  setupOneSignal: vi.fn(),
  isPushDisabled: () => false,
}))
vi.mock('../lib/incomingSound', () => ({
  persistMessageSoundEnabled: vi.fn(),
}))

const user = (id: string): Session => ({
  token: 'test-' + id, sessionId: id,
  user: { id: id === 'A' ? 1 : 2, email: id + '@test.invalid', username: id, displayName: id },
})

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (reason: unknown) => void
  const promise = new Promise<T>((res, rej) => { resolve = res; reject = rej })
  return { promise, resolve, reject }
}

function installEvent(userChoice: InstallPromptEvent['userChoice']) {
  let prompted = false
  return Object.assign(new Event('beforeinstallprompt'), {
    userChoice,
    prompt: vi.fn(async () => {
      if (prompted) throw new DOMException('Prompt already used', 'InvalidStateError')
      prompted = true
    }),
  })
}

function setup() {
  const previousAct = (globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT
  ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const setters = {
    setNotice: vi.fn(), setPushBusy: vi.fn(), setPushEnabled: vi.fn(),
    setPushPrompt: vi.fn(), setPushInitFailed: vi.fn(),
  }
  let actions: ReturnType<typeof usePushSettings>
  let promptState: [InstallPromptEvent | null, UsePushSettingsDeps['setInstallPrompt']]
  function Probe({ session }: { session: Session }) {
    promptState = useState<InstallPromptEvent | null>(null)
    actions = usePushSettings({
      apiFetch: vi.fn(), installPrompt: promptState[0], isStandalone: false,
      messageSound: { current: null }, messageSoundEnabledRef: { current: true },
      pushAppId: 'test-app', pushBusy: false, pushConfigured: true,
      pushEnabled: false, pushInitFailed: false, session,
      setInstallPrompt: promptState[1], setMessageSoundEnabled: vi.fn(),
      ...setters,
    } as UsePushSettingsDeps)
    return null
  }

  return {
    setters,
    get actions() { return actions! },
    get installPrompt() { return promptState[0] },
    async offerInstallPrompt(event: InstallPromptEvent) { await act(async () => promptState[1](event)) },
    async render(session: Session) { await act(async () => root.render(<Probe session={session} />)) },
    async close() {
      await act(async () => root.unmount())
      host.remove()
      ;(globalThis as typeof globalThis & { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = previousAct
    },
  }
}

afterEach(() => { vi.clearAllMocks() })

describe('push notification async session isolation', () => {
  it('does not show a test-push result from the first A visit after A → B → A', async () => {
    const probe = setup()
    const pending = deferred<Response>()
    sendTest.mockReturnValueOnce(pending.promise)
    try {
      await probe.render(user('A'))
      let outcome: Promise<boolean> | undefined
      await act(async () => { outcome = probe.actions.sendTestPush(false, true) })
      await probe.render(user('B'))
      await probe.render(user('A'))
      await act(async () => pending.resolve(new Response(JSON.stringify({ recipients: 2 }), { status: 200 })))
      expect(await outcome).toBe(false)
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
    } finally {
      await probe.close()
    }
  })

  it('does not apply an old OneSignal opt-in response to the new account UI', async () => {
    const probe = setup()
    const pending = deferred<{ optedIn: boolean; supported: boolean; permission: 'granted'; subscriptionId: string }>()
    enable.mockReturnValueOnce(pending.promise)
    try {
      await probe.render(user('A'))
      let operation: Promise<void> | undefined
      await act(async () => { operation = probe.actions.togglePush() })
      expect(probe.setters.setPushBusy).toHaveBeenCalledWith(true)
      await probe.render(user('B'))
      probe.setters.setPushBusy.mockClear()
      await act(async () => pending.resolve({
        optedIn: true, supported: true, permission: 'granted', subscriptionId: 'device-1',
      }))
      await operation
      expect(probe.setters.setPushEnabled).not.toHaveBeenCalled()
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
      expect(probe.setters.setPushBusy).not.toHaveBeenCalled()
      expect(sync).not.toHaveBeenCalled()
    } finally {
      await probe.close()
    }
  })
  it('does not update the UI after unmount while a push request is pending', async () => {
    const probe = setup()
    const pending = deferred<Response>()
    sendTest.mockReturnValueOnce(pending.promise)
    let closed = false
    try {
      await probe.render(user('A'))
      let outcome: Promise<boolean> | undefined
      await act(async () => { outcome = probe.actions.sendTestPush(false, true) })
      await probe.close()
      closed = true
      await act(async () => pending.resolve(new Response(JSON.stringify({ recipients: 1 }), { status: 200 })))
      expect(await outcome).toBe(false)
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
    } finally {
      if (!closed) await probe.close()
    }
  })

  it('still enables push and synchronizes the subscription in the active session', async () => {
    const probe = setup()
    enable.mockResolvedValueOnce({
      optedIn: true, supported: true, permission: 'granted', subscriptionId: 'device-1',
    })
    sync.mockResolvedValueOnce(new Response(null, { status: 204 }))
    try {
      await probe.render(user('A'))
      await act(async () => { await probe.actions.togglePush() })
      expect(probe.setters.setPushEnabled).toHaveBeenCalledWith(true)
      expect(probe.setters.setPushBusy.mock.calls.map(([busy]) => busy)).toEqual([true, false])
      expect(probe.setters.setNotice).toHaveBeenCalledWith('Đã bật thông báo Sovo.')
      expect(sync).toHaveBeenCalledOnce()
    } finally {
      await probe.close()
    }
  })

})

describe('PWA install prompt lifecycle', () => {
  it('prompts in the click, consumes a dismissed event and ignores a rapid second click', async () => {
    const probe = setup()
    const choice = deferred<{ outcome: 'dismissed' }>()
    const event = installEvent(choice.promise)
    try {
      await probe.render(user('A'))
      await probe.offerInstallPrompt(event)
      let operation!: Promise<void>
      await act(async () => {
        operation = probe.actions.installApp()
        expect(event.prompt).toHaveBeenCalledOnce()
        await probe.actions.installApp()
      })
      expect(probe.installPrompt).toBeNull()
      expect(event.prompt).toHaveBeenCalledOnce()
      await act(async () => { choice.resolve({ outcome: 'dismissed' }); await operation })
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice).toHaveBeenCalledOnce()
      expect(event.prompt).toHaveBeenCalledOnce()
    } finally {
      await probe.close()
    }
  })

  it('suppresses instructions on a separate click while a native prompt is pending', async () => {
    const probe = setup()
    const choice = deferred<{ outcome: 'dismissed' }>()
    try {
      await probe.render(user('A'))
      await probe.offerInstallPrompt(installEvent(choice.promise))
      let operation!: Promise<void>
      await act(async () => { operation = probe.actions.installApp() })
      expect(probe.installPrompt).toBeNull()

      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice).not.toHaveBeenCalled()

      // A newly offered event can be used even while the earlier choice is pending.
      const replacement = installEvent(Promise.resolve({ outcome: 'dismissed' }))
      await probe.offerInstallPrompt(replacement)
      await act(async () => probe.actions.installApp())
      expect(replacement.prompt).toHaveBeenCalledOnce()
      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice).not.toHaveBeenCalled()

      await act(async () => { choice.resolve({ outcome: 'dismissed' }); await operation })
      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice).toHaveBeenCalledOnce()
    } finally {
      await probe.close()
    }
  })

  it('lets a new visit request instructions while an old visit has a pending prompt', async () => {
    const probe = setup()
    const choice = deferred<{ outcome: 'dismissed' }>()
    try {
      await probe.render(user('A'))
      await probe.offerInstallPrompt(installEvent(choice.promise))
      let operation!: Promise<void>
      await act(async () => { operation = probe.actions.installApp() })
      await probe.render(user('B'))
      expect(probe.installPrompt).toBeNull()
      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice).toHaveBeenCalledOnce()
      await act(async () => { choice.resolve({ outcome: 'dismissed' }); await operation })
      expect(probe.setters.setNotice).toHaveBeenCalledOnce()
    } finally {
      await probe.close()
    }
  })

  it('preserves a newer event when an earlier event finishes accepted', async () => {
    const probe = setup()
    const choice = deferred<{ outcome: 'accepted' }>()
    const oldEvent = installEvent(choice.promise)
    const newEvent = installEvent(Promise.resolve({ outcome: 'accepted' }))
    try {
      await probe.render(user('A'))
      await probe.offerInstallPrompt(oldEvent)
      let operation!: Promise<void>
      await act(async () => { operation = probe.actions.installApp() })
      await probe.offerInstallPrompt(newEvent)
      await act(async () => { choice.resolve({ outcome: 'accepted' }); await operation })
      expect(probe.installPrompt).toBe(newEvent)
      await act(async () => probe.actions.installApp())
      expect(newEvent.prompt).toHaveBeenCalledOnce()
      expect(probe.installPrompt).toBeNull()
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
    } finally {
      await probe.close()
    }
  })

  it('falls back to the platform install instructions after a rejected prompt', async () => {
    const probe = setup()
    const userAgent = vi.spyOn(navigator, 'userAgent', 'get').mockReturnValue('iPhone')
    try {
      await probe.render(user('A'))
      await act(async () => probe.actions.installApp())
      expect(probe.setters.setNotice.mock.calls[0]?.[0]).toContain('iPhone')
      const event = installEvent(Promise.resolve({ outcome: 'dismissed' }))
      event.prompt.mockRejectedValueOnce(new DOMException('Prompt unavailable', 'InvalidStateError'))
      await probe.offerInstallPrompt(event)
      await act(async () => probe.actions.installApp())
      expect(probe.installPrompt).toBeNull()
      expect(probe.setters.setNotice.mock.calls[1]).toEqual(probe.setters.setNotice.mock.calls[0])
    } finally {
      userAgent.mockRestore()
      await probe.close()
    }
  })

  it.each(['account', 'route', 'unmount'])('does not show a rejection notice after %s changes', async (change) => {
    const probe = setup()
    const prompt = deferred<void>()
    const event = installEvent(Promise.resolve({ outcome: 'dismissed' }))
    event.prompt.mockReturnValueOnce(prompt.promise)
    const originalUrl = window.location.href
    let closed = false
    try {
      await probe.render(user('A'))
      await probe.offerInstallPrompt(event)
      let operation!: Promise<void>
      await act(async () => { operation = probe.actions.installApp() })
      if (change === 'account') await probe.render(user('B'))
      if (change === 'route') window.history.replaceState(null, '', '/feed')
      if (change === 'unmount') { await probe.close(); closed = true }
      await act(async () => { prompt.reject(new Error('Prompt unavailable')); await operation })
      expect(probe.setters.setNotice).not.toHaveBeenCalled()
    } finally {
      window.history.replaceState(null, '', originalUrl)
      if (!closed) await probe.close()
    }
  })
})
