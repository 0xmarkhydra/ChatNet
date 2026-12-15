// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import { SessionContext } from '@/shared/context/SessionContext'
import type { Session } from '@/shared/types/session'
import { createUiTranslator } from '@/shared/i18n/locale'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import { parseTravelPassport, type TravelTrip } from '../api/travelPassport'
import { createTravelRecovery } from '../utils/travelRecovery'
import ProfileTravelManager from './ProfileTravelManager'

const trip: TravelTrip = { id: 'f80cf213-80a8-4fc0-979e-b791ccb96ef4', title: 'Restored trip', destination: 'Hà Nội', startDate: '2026-12-10', endDate: '2026-12-12', shared: false, current: false, lookingForCompanion: false }
const t = createUiTranslator('vi')
const session = (id: number): Session => ({ sessionId: 'session-' + id, token: 'fixture-only', user: { id, username: 'user' + id, displayName: 'Fixture', email: '' } })

describe('travel manager recovery', () => {
  it('restores an unconfirmed trip, verifies only by GET, and does not expose another account draft', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const values = new Map<string, string>()
    const storage = { getItem: (key: string) => values.get(key) ?? null, setItem: (key: string, value: string) => { values.set(key, value) }, removeItem: (key: string) => { values.delete(key) } }
    vi.stubGlobal('localStorage', storage)
    const journal = createTravelRecovery(storage, 1)
    journal.read()
    journal.write({ draft: trip, pending: { kind: 'save', trip } })
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const retry = vi.fn()
    const request = vi.fn(async (_path: string, _init?: RequestInit) => Response.json({ trips: [trip], nextCursor: null }))
    const passport = { data: parseTravelPassport({ isOwner: true, visibility: 'details', geographyStatus: 'ready', catalogVersion: 'test' }, true), catalog: null, busy: false, error: false, retry } satisfies TravelPassportState
    async function open(id: number) {
      const value = session(id)
      await act(async () => root.render(<SessionContext.Provider value={{ session: value, sessionRef: { current: value } }}>
        <ProfileTravelManager key={value.sessionId} sessionKey={value.sessionId} username={value.user.username} request={request} passport={passport}/>
      </SessionContext.Provider>))
      const button = [...host.querySelectorAll('button')].find(item => item.textContent?.includes(t('profile.managePassport')))
      expect(button).toBeDefined()
      await act(async () => button!.click())
      expect(document.querySelector('[role="dialog"]')).not.toBeNull()
    }
    try {
      await open(2)
      expect(document.querySelector('[role="dialog"]')?.textContent).not.toContain(t('profile.travelRecoveryHint'))
      expect(document.querySelector<HTMLInputElement>('[role="dialog"] input[value="Restored trip"]')).toBeNull()
      await open(1)
      const dialog = document.querySelector('[role="dialog"]')!
      expect(dialog.textContent).toContain(t('profile.travelRecoveryHint'))
      expect(dialog.querySelector<HTMLInputElement>('input[value="Restored trip"]')?.disabled).toBe(true)
      expect(request.mock.calls.every(([, init]) => !init?.method)).toBe(true)
      const verify = [...dialog.querySelectorAll('button')].find(item => item.textContent === t('profile.travelRecoveryVerify'))
      expect(verify?.disabled).toBe(false)
      await act(async () => verify!.click())
      expect(retry).toHaveBeenCalledOnce()
      expect(createTravelRecovery(storage, 1).read()).toEqual({ draft: null, pending: null })
      expect(document.querySelector('[role="dialog"]')?.textContent).not.toContain(t('profile.travelRecoveryHint'))
      expect(request.mock.calls.every(([, init]) => !init?.method)).toBe(true)
    } finally {
      await act(async () => root.unmount())
      host.remove()
      values.clear()
      vi.unstubAllGlobals()
    }
  })
})
