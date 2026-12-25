// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterAll, afterEach, beforeEach, expect, it, vi } from 'vitest'
import { UiLocaleContext, createUiTranslator } from '@/shared/i18n/locale'
import type { TravelSocial } from '../api/travelSocialTypes'
import type { TravelSocialState } from '../hooks/useTravelSocial'
import ProfileJoinRequest from './ProfileJoinRequest'
import ProfileNextPoll from './ProfileNextPoll'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
afterAll(() => vi.unstubAllGlobals())
const t = createUiTranslator('en')
const change = vi.fn(async () => true)
const poll = { endsAt: new Date(Date.now() + 2.5 * 86_400_000).toISOString(), open: true, myVote: null, draft: null, options: [{ id: 'a', place: 'Huế', votes: 3 }, { id: 'b', place: 'Sa Pa', votes: 1 }] }
const social = (data: Partial<TravelSocial> = {}, failed: string | null = null): TravelSocialState => ({ data: { joinRequests: [], join: 'none', poll, companions: [], ...data }, busy: false, failed, loadFailed: false, change, retry() {} })
let host: HTMLDivElement
let root: ReturnType<typeof createRoot>
beforeEach(() => { change.mockClear(); host = document.createElement('div'); document.body.append(host); root = createRoot(host) })
afterEach(() => { act(() => root.unmount()); host.remove() })
const render = (node: React.ReactNode) => act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}>{node}</UiLocaleContext.Provider>))
const click = (label: string) => act(async () => [...host.querySelectorAll('button')].find(item => item.textContent?.includes(label))!.click())

it('hides results from visitors until they vote', async () => {
  await render(<ProfileNextPoll social={social({ poll: { ...poll, options: poll.options.map(option => ({ ...option, votes: null })) } })} visitorOf="Nam" />)
  expect(host.textContent).not.toContain(t('profile.pollCount', { count: 3 }))
  await click('Huế')
  expect(change).toHaveBeenLastCalledWith({ path: '/vote', body: { option: 'a' } })
  await render(<ProfileNextPoll social={social({ poll: { ...poll, myVote: 'a' } })} visitorOf="Nam" />)
  expect(host.textContent).toContain(t('profile.pollCount', { count: 3 }))
  await click('Huế')
  expect(change).toHaveBeenLastCalledWith({ path: '/vote', body: { option: null } })
})

it('lets the owner draft the leading place but not vote', async () => {
  await render(<ProfileNextPoll social={social()} />)
  expect(host.querySelector('[aria-pressed]')).toBeNull()
  await click(t('profile.pollDecide', { place: 'Huế' }))
  expect(change).toHaveBeenLastCalledWith({ path: '/draft', body: { option: 'a' } })
})

it('answers and undoes a join request, and reports a failed save', async () => {
  const request = { tripId: 'r', tripTitle: 'Trip', username: 'bao', displayName: 'Bảo', status: 'pending' as const }
  await render(<ProfileJoinRequest social={social({ joinRequests: [request] }, '/join-requests/r/bao')} />)
  expect(host.querySelector('[role=alert]')).not.toBeNull()
  await click(t('profile.joinAccept'))
  expect(change).toHaveBeenLastCalledWith({ path: '/join-requests/r/bao', body: { status: 'accepted' } })
  await render(<ProfileJoinRequest social={social({ joinRequests: [{ ...request, status: 'accepted' }] })} />)
  expect(host.textContent).toContain(t('profile.joinAccepted', { name: 'Bảo', trip: 'Trip' }))
  await click(t('common.undo'))
  expect(change).toHaveBeenLastCalledWith({ path: '/join-requests/r/bao', body: { status: 'pending' } })
})

it('creates a poll from at least two different places', async () => {
  await render(<ProfileNextPoll social={social({ poll: null })} />)
  await click(t('profile.pollCreate'))
  const type = (index: number, value: string) => act(async () => {
    const input = host.querySelectorAll('input')[index]
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  const submit = () => host.querySelector<HTMLButtonElement>('button[type=submit]')!
  await type(0, 'Huế'); await type(1, ' huế ')
  expect(submit().disabled).toBe(true)
  await type(1, ' Sa Pa ')
  await act(async () => submit().click())
  expect(change).toHaveBeenLastCalledWith({ path: '/poll', body: { places: ['Huế', 'Sa Pa'], days: 3 } })
  await render(<ProfileNextPoll social={social({ poll: null })} visitorOf="Nam" />)
  expect(host.textContent).toBe('')
})

it('keeps undo for the last answer next to the following request', async () => {
  const bao = { tripId: 'r', tripTitle: 'Trip', username: 'bao', displayName: 'Bảo', status: 'accepted' as const }
  await render(<ProfileJoinRequest social={social({ joinRequests: [{ ...bao, username: 'linh', displayName: 'Linh', status: 'pending' }, bao] })} />)
  await click(t('common.undo'))
  expect(change).toHaveBeenLastCalledWith({ path: '/join-requests/r/bao', body: { status: 'pending' } })
  await click(t('common.later'))
  expect(change).toHaveBeenLastCalledWith({ path: '/join-requests/r/linh', body: { status: 'later' } })
})
