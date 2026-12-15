// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import type { PendingStoryView, Story } from '../types'
import StoryTray from './StoryTray'

let root: Root
let host: HTMLDivElement

const story = (id: number, author: string, createdAt: string): Story => ({
  id, author, authorDisplayName: author, createdAt, expiresAt: '2099-01-01T00:00:00Z', text: 'Xin chào', background: 'indigo',
})
const stories = [story(1, 'an', '2026-11-24T08:00:00Z'), story(2, 'binh', '2026-11-24T09:00:00Z'), story(3, 'me', '2026-11-24T07:00:00Z')]

beforeEach(() => {
  (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => { await act(async () => root.unmount()); host.remove() })

function render(seen: Set<number>, handlers: { pending?: PendingStoryView; onRetry?: () => void; onCancel?: () => void; onOpen?: (id: number) => void; onCreate?: () => void } = {}) {
  return act(async () => root.render(
    <StoryTray username="me" displayName="Tôi" stories={stories} seen={seen} busy={false} pending={handlers.pending} onRetry={handlers.onRetry} onCancel={handlers.onCancel}
      onCreate={handlers.onCreate ?? (() => {})} onOpen={handlers.onOpen ?? (() => {})} />,
  ))
}

describe('StoryTray', () => {
  it('puts the own story first, then one card per friend with seen state', async () => {
    await render(new Set([1]))
    const labels = [...host.querySelectorAll('button')].map(button => button.getAttribute('aria-label'))
    expect(labels).toContain('Xem Story của binh, chưa xem')
    expect(labels).toContain('Xem Story của an, đã xem')
    expect(labels.indexOf('Xem tin của bạn')).toBe(1)
  })

  it('opens the first unseen story of a person and wires the other actions', async () => {
    const onOpen = vi.fn(), onCreate = vi.fn()
    await render(new Set(), { onOpen, onCreate })
    const byLabel = (label: string) => host.querySelector(`button[aria-label^="${label}"]`) as HTMLButtonElement
    await act(async () => byLabel('Xem Story của binh').click())
    expect(onOpen).toHaveBeenCalledWith(2)
    await act(async () => byLabel('Tạo Story mới').click())
    expect(onCreate).toHaveBeenCalled()
  })

  it('shows upload progress in place of the create card while posting', async () => {
    await render(new Set(), { pending: { status: 'posting', percent: 62, kind: 'Ảnh' } })
    expect(host.querySelector('[role="status"]')?.textContent).toContain('Đang đăng 62%')
    expect(host.querySelector('button[aria-label="Tạo Story mới"]')).toBeNull()
  })

  it('offers retry and cancel when posting failed', async () => {
    const onRetry = vi.fn(), onCancel = vi.fn()
    await render(new Set(), { pending: { status: 'failed', percent: null, kind: 'Chữ' }, onRetry, onCancel })
    const button = (text: string) => [...host.querySelectorAll('button')].find(b => b.textContent === text) as HTMLButtonElement
    await act(async () => button('Thử lại').click())
    await act(async () => button('Hủy').click())
    expect(onRetry).toHaveBeenCalled()
    expect(onCancel).toHaveBeenCalled()
  })

  it('does not offer a blind Story POST retry after an uncertain server acknowledgement', async () => {
    const onRetry = vi.fn()
    const onCancel = vi.fn()
    await render(new Set(), { pending: { status: 'unconfirmed', percent: null, kind: 'Chữ' }, onRetry, onCancel })
    expect(host.querySelector('[role="alert"]')?.textContent).toContain('Chưa xác nhận Story')
    expect([...host.querySelectorAll('button')].some(button => button.textContent === 'Thử lại')).toBe(false)
    const cancel = [...host.querySelectorAll('button')].find(button => button.textContent === 'Hủy')!
    await act(async () => cancel.click())
    expect(onRetry).not.toHaveBeenCalled()
    expect(onCancel).toHaveBeenCalledOnce()
  })

  it('drops focus after a pointer open but keeps it for the keyboard', async () => {
    await render(new Set())
    const card = host.querySelector('button[aria-label^="Xem Story của binh"]') as HTMLButtonElement
    card.focus()
    await act(async () => { card.dispatchEvent(new MouseEvent('click', { bubbles: true, detail: 1 })) })
    expect(document.activeElement).not.toBe(card)
    card.focus()
    await act(async () => card.click())
    expect(document.activeElement).toBe(card)
  })
})