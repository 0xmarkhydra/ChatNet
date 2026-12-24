// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import ReactionParticipantsDialog from './ReactionParticipantsDialog'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

afterEach(() => {
  document.body.style.overflow = ''
  document.body.innerHTML = ''
  vi.clearAllMocks()
})

it('locks background scrolling and restores the opener focus and prior overflow on close', async () => {
  const opener = document.createElement('button')
  const host = document.createElement('div')
  document.body.append(opener, host)
  opener.focus()
  document.body.style.overflow = 'auto'
  const root = createRoot(host)
  const onClose = vi.fn()
  const request = vi.fn(async () => ({ ok: true, json: async () => ({ items: [], hasMore: false }) }) as Response)

  await act(async () => {
    root.render(<ReactionParticipantsDialog kind="post" id={12} request={request} onClose={onClose} />)
  })

  const dialog = document.querySelector('[role="dialog"]') as HTMLElement
  const close = dialog.querySelector('.reaction-users-close') as HTMLButtonElement
  expect(document.body.style.overflow).toBe('hidden')
  expect(document.activeElement).toBe(close)

  await act(async () => {
    close.click()
  })
  expect(onClose).toHaveBeenCalledTimes(1)

  await act(async () => root.unmount())
  expect(document.body.style.overflow).toBe('auto')
  expect(document.activeElement).toBe(opener)
})

it('wraps Tab and Shift+Tab among controls without losing dialog focus', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const request = vi.fn(async () => ({ ok: true, json: async () => ({ items: [], hasMore: false }) }) as Response)
  await act(async () => {
    root.render(<ReactionParticipantsDialog
      kind="message"
      id={42}
      reactions={[{ emoji: '❤️', count: 1 }]}
      request={request}
      onClose={vi.fn()}
    />)
  })
  const dialog = document.querySelector('[role="dialog"]') as HTMLElement
  const buttons = Array.from(dialog.querySelectorAll<HTMLButtonElement>('button:not(:disabled)'))
  buttons[buttons.length - 1].focus()
  buttons[buttons.length - 1].dispatchEvent(new KeyboardEvent('keydown', {
    key: 'Tab', bubbles: true, cancelable: true,
  }))
  expect(document.activeElement).toBe(buttons[0])
  buttons[0].dispatchEvent(new KeyboardEvent('keydown', {
    key: 'Tab', shiftKey: true, bubbles: true, cancelable: true,
  }))
  expect(document.activeElement).toBe(buttons[buttons.length - 1])
  await act(async () => root.unmount())
})

it('announces loading as busy while keeping the list available to screen readers', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const request = vi.fn(() => new Promise<Response>(() => {}))
  await act(async () => {
    root.render(<ReactionParticipantsDialog kind="post" id={21} request={request} onClose={vi.fn()} />)
  })
  const list = document.querySelector('.reaction-users-list') as HTMLElement
  expect(list.getAttribute('aria-live')).toBe('polite')
  expect(list.getAttribute('aria-busy')).toBe('true')
  expect(list.textContent).toContain('Đang tải danh sách')
  await act(async () => root.unmount())
})

it('closes on Escape and backdrop click without closing on dialog clicks', async () => {
  const opener = document.createElement('button')
  const host = document.createElement('div')
  document.body.append(opener, host)
  opener.focus()
  const root = createRoot(host)
  const onClose = vi.fn()
  const request = vi.fn(async () => ({ ok: true, json: async () => ({ items: [], hasMore: false }) }) as Response)
  await act(async () => {
    root.render(<ReactionParticipantsDialog kind="post" id={9} request={request} onClose={onClose} />)
  })
  const dialog = document.querySelector('.reaction-users-dialog') as HTMLElement
  const backdrop = document.querySelector('.reaction-users-backdrop') as HTMLElement
  await act(async () => {
    dialog.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }))
  })
  expect(onClose).not.toHaveBeenCalled()
  await act(async () => {
    dialog.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))
  })
  expect(onClose).toHaveBeenCalledTimes(1)
  await act(async () => {
    backdrop.dispatchEvent(new MouseEvent('mousedown', { bubbles: true }))
  })
  expect(onClose).toHaveBeenCalledTimes(2)
  await act(async () => root.unmount())
  expect(document.activeElement).toBe(opener)
})

it('shows a recoverable error and retries loading the first page', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const request = vi.fn()
    .mockResolvedValueOnce({ ok: false, status: 503 } as Response)
    .mockResolvedValueOnce({ ok: true, json: async () => ({ items: [], hasMore: false }) } as Response)
  await act(async () => {
    root.render(<ReactionParticipantsDialog kind="message" id={7} request={request} onClose={vi.fn()} />)
  })
  expect(document.querySelector('[role="alert"]')?.textContent).toContain('Không tải được')
  const retry = document.querySelector('.reaction-users-more') as HTMLButtonElement
  expect(retry.textContent).toContain('Thử lại')
  await act(async () => retry.click())
  expect(request).toHaveBeenCalledTimes(2)
  expect(document.querySelector('[role="alert"]')).toBeNull()
  expect(document.querySelector('.reaction-users-list')?.getAttribute('aria-busy')).toBe('false')
  await act(async () => root.unmount())
})

it.each([
  ['next page', false, true],
  ['retry', true, true],
  ['next page with focus elsewhere in the dialog', false, false],
])('keeps focus in the dialog during %s', async (_case, firstPageFailed, focusAction) => {
  const opener = document.createElement('button')
  const host = document.createElement('div')
  document.body.append(opener, host)
  opener.focus()
  const root = createRoot(host)
  const onClose = vi.fn()
  const firstItem = { userId: 1, username: 'one', displayName: 'One', emoji: '❤️' }
  let resolvePage!: (response: Response) => void
  const page = new Promise<Response>(resolve => { resolvePage = resolve })
  const request = vi.fn()
    .mockResolvedValueOnce(firstPageFailed
      ? new Response(null, { status: 503 })
      : Response.json({ items: [firstItem], hasMore: true }))
    .mockReturnValueOnce(page)

  try {
    await act(async () => {
      root.render(<ReactionParticipantsDialog
        kind="message" id={42} request={request} onClose={onClose}
        reactions={[{ emoji: '❤️', count: 2 }]}
      />)
    })
    const dialog = document.querySelector('[role="dialog"]') as HTMLElement
    const close = dialog.querySelector('.reaction-users-close') as HTMLButtonElement
    const action = dialog.querySelector('.reaction-users-more') as HTMLButtonElement
    const lastFilter = dialog.querySelector('.reaction-users-tabs button:last-child') as HTMLButtonElement
    const keyboard = (key: string, shiftKey = false) => document.activeElement?.dispatchEvent(new KeyboardEvent('keydown', {
      key, shiftKey, bubbles: true, cancelable: true,
    }))

    const focusBefore = focusAction ? action : lastFilter
    focusBefore.focus()
    expect(document.activeElement).toBe(focusBefore)
    await act(async () => action.click())
    expect(dialog.querySelector('.reaction-users-more')).toBeNull()
    expect(dialog.querySelector('.reaction-users-list')?.getAttribute('aria-busy')).toBe('true')
    expect(request.mock.calls.map(([path]) => path)).toEqual([
      '/api/messages/42/reactions?offset=0',
      '/api/messages/42/reactions?offset=' + (firstPageFailed ? '0' : '1'),
    ])
    expect(document.activeElement).toBe(focusAction ? close : lastFilter)

    if (focusAction) {
      keyboard('Tab', true)
      expect(document.activeElement).toBe(lastFilter)
      keyboard('Tab')
      expect(document.activeElement).toBe(close)
    }
    await act(async () => { resolvePage(Response.json({ items: [], hasMore: false })); await page })
    expect(dialog.querySelector('.reaction-users-list')?.getAttribute('aria-busy')).toBe('false')
    expect(document.activeElement).toBe(focusAction ? close : lastFilter)
    keyboard('Escape')
    expect(onClose).toHaveBeenCalledOnce()
  } finally {
    await act(async () => root.unmount())
    expect(document.activeElement).toBe(opener)
  }
})
