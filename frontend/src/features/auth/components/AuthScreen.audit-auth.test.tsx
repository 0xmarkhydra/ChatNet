// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useAuthFlow } from '../hooks/useAuthFlow'
import AuthScreen from './AuthScreen'

vi.mock('../../../platform/desktop', () => ({ isDesktopBuild: false }))
vi.mock('../../i18n', () => ({
  loadAppLocalePreference: () => 'vi', saveAppLocalePreference: vi.fn(),
}))

if (!HTMLDialogElement.prototype.showModal) {
  HTMLDialogElement.prototype.showModal = function () { this.open = true }
  HTMLDialogElement.prototype.close = function () { this.open = false }
}

const validOtp = { verificationToken: 'initial-otp', emailMasked: 'q***@example.test', expiresInSeconds: 30 }
const json = (value: object, status = 200) => new Response(JSON.stringify(value), { status })

async function mount() {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const save = vi.fn()
  function Login() { return <AuthScreen {...useAuthFlow(save)} /> }
  await act(async () => root.render(<Login />))
  const button = (label: string) => {
    const match = Array.from(host.querySelectorAll('button')).find((node) => node.textContent?.trim().includes(label))
    if (!match) throw new Error('Missing user action ' + label)
    return match
  }
  const fill = async (id: string, text: string) => {
    const input = host.querySelector<HTMLInputElement>(`#${id}`)!
    await act(async () => {
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, text)
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
  }
  const click = async (label: string) => act(async () => button(label).click())
  return {
    host, save, button, click, fill,
    async beginOtp() {
      await fill('auth-email', 'qa@example.test')
      await click('Gửi mã OTP')
      expect(host.querySelector('h2')?.textContent).toBe('Xác thực email')
    },
    async close() { await act(async () => root.unmount()); host.remove() },
  }
}

afterEach(() => {
  globalThis.localStorage?.clear()
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

describe('auth screen edge cases', () => {
  it('keeps invalid fields accessible and localized without submitting', async () => {
    const load = vi.fn()
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      const submit = ui.host.querySelector<HTMLButtonElement>('.auth-login-card button[type="submit"]')!
      await act(async () => submit.click())
      expect(ui.host.querySelector('#auth-email')?.getAttribute('aria-describedby')).toBe('auth-email-error')
      expect(ui.host.querySelector('#auth-password')).toBeNull()
      expect(ui.host.querySelector('#auth-email-error')?.textContent).toBe('Email là bắt buộc.')
      await ui.fill('auth-email', 'invalid')
      expect(ui.host.querySelector('#auth-email-error')?.textContent).toBe('Nhập email hợp lệ.')
      const select = ui.host.querySelector<HTMLSelectElement>('#auth-mobile-language')!
      await act(async () => { select.value = 'en'; select.dispatchEvent(new Event('change', { bubbles: true })) })
      expect(ui.host.querySelector('#auth-email-error')?.textContent).toBe('Enter a valid email address.')
      await ui.fill('auth-email', 'qa@example.test')
      expect(ui.host.querySelector('#auth-email-error')).toBeNull()
      expect(load).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('accepts neither an incomplete OTP nor a complete OTP after its expiry', async () => {
    vi.useFakeTimers()
    const load = vi.fn().mockResolvedValueOnce(json({ ...validOtp, expiresInSeconds: 1 }, 202))
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.beginOtp()
      await ui.fill('auth-otp-code', '12345')
      expect(ui.button('Xác minh và tiếp tục').disabled).toBe(true)
      await ui.fill('auth-otp-code', '123456')
      expect(ui.button('Xác minh và tiếp tục').disabled).toBe(false)
      await act(async () => vi.advanceTimersByTime(1_000))
      expect(ui.host.textContent).toContain('Mã đã hết hạn')
      expect(ui.button('Xác minh và tiếp tục').disabled).toBe(true)
      await ui.click('Xác minh và tiếp tục')
      expect(load).toHaveBeenCalledOnce()
      expect(ui.save).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('keeps an OTP form recoverable after a provider rate limit', async () => {
    const load = vi.fn().mockResolvedValueOnce(json(validOtp, 202))
      .mockResolvedValueOnce(json({ error: 'Đợi trước khi gửi lại mã.' }, 429))
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.beginOtp()
      await ui.fill('auth-otp-code', '123456')
      await ui.click('Gửi lại')
      expect(ui.host.querySelector('[role="alert"]')?.textContent).toContain('Đợi trước khi gửi lại mã.')
      expect(ui.host.querySelector<HTMLInputElement>('#auth-otp-code')?.value).toBe('123456')
      expect(ui.button('Gửi lại').disabled).toBe(false)
      expect(ui.save).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('uses only the newest verification token after an accepted resend', async () => {
    const load = vi.fn().mockResolvedValueOnce(json(validOtp, 202))
      .mockResolvedValueOnce(json({ ...validOtp, verificationToken: 'new-otp' }))
      .mockResolvedValueOnce(json({ error: 'Mã không đúng.' }, 401))
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.beginOtp()
      await ui.fill('auth-otp-code', '111111')
      await ui.click('Gửi lại')
      expect(ui.host.querySelector<HTMLInputElement>('#auth-otp-code')?.value).toBe('')
      await ui.fill('auth-otp-code', '222222')
      await ui.click('Xác minh và tiếp tục')
      expect(JSON.parse(load.mock.calls[2][1].body)).toEqual({ token: 'new-otp', code: '222222' })
      expect(ui.host.querySelector('[role="alert"]')?.textContent).toBe('Mã không đúng.')
    } finally { await ui.close() }
  })

  it('does not replace the active OTP with an invalid successful resend payload', async () => {
    const load = vi.fn().mockResolvedValueOnce(json(validOtp, 202))
      .mockResolvedValueOnce(json({ emailMasked: validOtp.emailMasked, expiresInSeconds: 30 }))
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.beginOtp()
      await ui.fill('auth-otp-code', '123456')
      await ui.click('Gửi lại')
      expect(ui.host.querySelector('[role="alert"]')).not.toBeNull()
      expect(ui.host.querySelector<HTMLInputElement>('#auth-otp-code')?.value).toBe('123456')
    } finally { await ui.close() }
  })

  it('offers email codes as the only sign-in method', async () => {
    const load = vi.fn().mockResolvedValue(json(validOtp, 202))
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.fill('auth-email', 'qa@example.test')
      expect(ui.host.querySelector('input[type="password"]')).toBeNull()
      expect(ui.host.querySelector('.auth-secondary-actions')).toBeNull()
      expect(ui.host.textContent).not.toMatch(/Google|mật khẩu|ChatNet/i)
      expect(load).not.toHaveBeenCalled()
      await ui.click('Gửi mã OTP')
      expect(load.mock.calls[0][0]).toMatch(/\/api\/auth\/email\/start$/)
      expect(JSON.parse(load.mock.calls[0][1].body)).toEqual({ email: 'qa@example.test' })
      expect(ui.save).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('closes and reopens the accessible dialog without submitting', async () => {
    const load = vi.fn()
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      const dialog = ui.host.querySelector('dialog')!
      expect(dialog.open).toBe(true)
      expect(ui.host.querySelector('#' + dialog.getAttribute('aria-labelledby'))?.textContent).toBe('Đăng nhập')
      await act(async () => { dialog.dispatchEvent(new Event('cancel', { cancelable: true })) })
      expect(dialog.open).toBe(false)
      const reopen = ui.host.querySelector<HTMLButtonElement>('.auth-content > button')!
      expect(document.activeElement).toBe(reopen)
      await act(async () => reopen.click())
      expect(dialog.open).toBe(true)
      expect(load).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('keeps the dialog stable during a pending code request, then resets on close', async () => {
    let finish!: (response: Response) => void
    const pending = new Promise<Response>(resolve => { finish = resolve })
    const load = vi.fn().mockReturnValue(pending)
    vi.stubGlobal('fetch', load)
    const ui = await mount()
    try {
      await ui.fill('auth-email', 'qa@example.test')
      await ui.click('Gửi mã OTP')
      const dialog = ui.host.querySelector('dialog')!
      await act(async () => { dialog.dispatchEvent(new Event('cancel', { cancelable: true })) })
      expect(dialog.open).toBe(true)
      expect(load).toHaveBeenCalledOnce()
      await act(async () => { finish(json(validOtp, 202)) })
      expect(ui.host.querySelector('h2')?.textContent).toBe('Xác thực email')
      await act(async () => { dialog.dispatchEvent(new Event('cancel', { cancelable: true })) })
      expect(dialog.open).toBe(false)
      await act(async () => { ui.host.querySelector<HTMLButtonElement>('.auth-content > button')!.click() })
      expect(dialog.open).toBe(true)
      expect(ui.host.querySelector<HTMLInputElement>('#auth-email')?.value).toBe('qa@example.test')
      expect(ui.host.querySelector('#auth-otp-code')).toBeNull()
      expect(load).toHaveBeenCalledOnce()
      expect(ui.save).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('switches between the five languages and preserves the entered email without submitting', async () => {
    const ui = await mount()
    try {
      await ui.fill('auth-email', 'qa@example.test')
      const select = ui.host.querySelector<HTMLSelectElement>('#auth-mobile-language')!
      expect(Array.from(select.options).map(option => option.value)).toEqual(['vi','en','zh','ja','ko'])
      for (const [locale, heading] of [['zh','欢迎回来'],['ja','おかえりなさい'],['ko','다시 오신 것을 환영합니다'],['en','Welcome back']]) {
        await act(async () => { select.value = locale; select.dispatchEvent(new Event('change', { bubbles: true })) })
        expect(ui.host.querySelector('h2')?.textContent).toBe(heading)
      }
      expect(ui.button('Send OTP code').type).toBe('submit')
      expect(ui.host.textContent).not.toMatch(/Google|password|ChatNet/i)
      expect(ui.host.querySelector<HTMLInputElement>('#auth-email')?.value).toBe('qa@example.test')
      expect(ui.save).not.toHaveBeenCalled()
    } finally { await ui.close() }
  })

  it('hides footer legal/support links until each has a real destination', async () => {
    const ui = await mount()
    try {
      const footer = ui.host.querySelector('footer')
      expect(footer?.querySelectorAll('a').length ?? 0).toBe(0)
      expect(footer?.textContent).not.toMatch(/Quyền riêng tư|Điều khoản|Hỗ trợ/)
    } finally { await ui.close() }
  })
})
