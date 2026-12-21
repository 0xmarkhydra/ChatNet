// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import type { Session } from '@/shared/types/session'
import { createUiTranslator } from '@/shared/i18n/locale'
import { parseTravelPassport, type TravelTrip } from '../api/travelPassport'
import { createTravelRecovery } from '../lib/travelRecovery'
import ProfileTravelManager from './ProfileTravelManager'

const t = createUiTranslator('vi')
const trip: TravelTrip = { id: 'f80cf213-80a8-4fc0-979e-b791ccb96ef4', title: 'Restored trip', destination: 'Hanoi', startDate: '2026-01-01', endDate: '2026-01-02', shared: false, current: false, lookingForCompanion: false }
const raw = { isOwner: true, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'test' }
const session = (id: number): Session => ({ sessionId: 'session-' + id, token: 'fixture', user: { id, username: 'user' + id, displayName: 'Fixture', email: '' } })

it('restores pending state only for its account, checks via GET, and blocks mismatched sessions', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const records = new Map<string, string>()
  const storage = { getItem: (key: string) => records.get(key) ?? null, setItem: (key: string, value: string) => { records.set(key, value) }, removeItem: (key: string) => { records.delete(key) } }
  vi.stubGlobal('localStorage', storage)
  const descriptor = Object.getOwnPropertyDescriptor(navigator, 'locks')
  Object.defineProperty(navigator, 'locks', { configurable: true, value: { request: async (_: string, _options: unknown, callback: (lock: object) => Promise<unknown>) => callback({}) } })
  const journal = createTravelRecovery(storage, 1)
  journal.read(); journal.write({ kind: 'save', trip })
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const retry = vi.fn()
  const request = vi.fn(async (path: string, _init?: RequestInit) => Response.json(path.includes('/trips?') ? { trips: [trip], nextCursor: null } : raw))
  const passport = { data: parseTravelPassport(raw, true), catalog: null, busy: false, error: false, retry }
  async function render(id: number, key = 'session-' + id) {
    const value = session(id)
    await act(async () => root.render(<SessionContext.Provider value={{ session: value, sessionRef: { current: value } }}>
      <ProfileTravelManager sessionKey={key} username={value.user.username} request={request} passport={passport}/>
    </SessionContext.Provider>))
  }
  async function open(id: number) {
    await render(id)
    const trigger = [...host.querySelectorAll('button')].find(item => item.textContent?.includes(t('profile.managePassport')))
    expect(trigger).toBeDefined()
    await act(async () => trigger!.click())
    expect(document.querySelector('[role="dialog"]')).not.toBeNull()
  }
  try {
    await render(2, 'wrong-session')
    expect(host.querySelector('button')).toBeNull()
    await open(2)
    expect(document.querySelector('[role="dialog"]')?.textContent).not.toContain(t('profile.travelRecoveryHint'))
    await open(1)
    const dialog = document.querySelector('[role="dialog"]')!
    expect(dialog.textContent).toContain(t('profile.travelRecoveryHint'))
    expect(dialog.querySelector<HTMLInputElement>('input[value="Restored trip"]')?.disabled).toBe(true)
    const verify = [...dialog.querySelectorAll('button')].find(item => item.textContent === t('profile.travelRecoveryVerify'))
    expect(verify?.disabled).toBe(false)
    await act(async () => verify!.click())
    expect(retry).toHaveBeenCalledOnce()
    expect(createTravelRecovery(storage, 1).read()).toBeNull()
    expect(request.mock.calls.every(([, init]) => !init?.method)).toBe(true)

    // An ambiguous privacy write must be durable before it leaves the browser.
    const intent = { kind: 'visibility', visibility: 'private' } as const
    request.mockImplementation(async (path, init) => {
      if (init?.method === 'PUT') {
        expect(createTravelRecovery(storage, 1).read()).toEqual(intent)
        throw new TypeError('Lost acknowledgement')
      }
      return Response.json(path.includes('/trips?') ? { trips: [trip], nextCursor: null } : raw)
    })
    const select = document.querySelector<HTMLSelectElement>('[role="dialog"] select')!
    await act(async () => {
      select.value = 'private'
      select.dispatchEvent(new Event('change', { bubbles: true }))
    })
    const save = [...document.querySelectorAll<HTMLButtonElement>('[role="dialog"] button')].find(item => item.textContent === t('common.saveChanges'))!
    expect(save.disabled).toBe(false)
    await act(async () => save.click())
    expect(createTravelRecovery(storage, 1).read()).toEqual(intent)
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
    await open(2)
    expect(document.querySelector('[role="dialog"]')?.textContent).not.toContain(t('profile.travelRecoveryHint'))
    await open(1)
    expect(document.querySelector('[role="dialog"]')?.textContent).toContain(t('profile.travelRecoveryHint'))
    const check = [...document.querySelectorAll<HTMLButtonElement>('[role="dialog"] button')].find(item => item.textContent === t('profile.travelRecoveryVerify'))!
    await act(async () => check.click())
    expect(createTravelRecovery(storage, 1).read()).toEqual(intent)
    expect(request.mock.calls.filter(([, init]) => init?.method === 'PUT')).toHaveLength(1)
  } finally {
    await act(async () => root.unmount())
    host.remove()
    if (descriptor) Object.defineProperty(navigator, 'locks', descriptor)
    else Reflect.deleteProperty(navigator, 'locks')
    vi.unstubAllGlobals()
  }
})
