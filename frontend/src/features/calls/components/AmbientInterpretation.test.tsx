// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import AmbientInterpretation from './AmbientInterpretation'
import * as ambientLive from '../api/ambientLive'
import { canDistinguishSpeakers } from '../lib/interpretationLanguages'
import { UiLocaleContext } from '@/shared/i18n/locale'

class FakeRecognition {
  static latest: FakeRecognition
  lang = ''
  continuous = false
  interimResults = false
  onresult: ((event: { resultIndex: number; results: Array<{ isFinal: boolean; 0: { transcript: string } }> }) => void) | null = null
  onerror: ((event: { error: string }) => void) | null = null
  onend: (() => void) | null = null
  start = vi.fn()
  abort = vi.fn()
  constructor() { FakeRecognition.latest = this }
  emit(transcript: string, isFinal = true) {
    this.onresult?.({ resultIndex: 0, results: [{ isFinal, 0: { transcript } }] })
  }
}

const cleanup: Array<() => void> = []
beforeEach(() => {
  const values = new Map<string, string>()
  const storage: Storage = {
    get length() { return values.size },
    clear: () => values.clear(),
    getItem: key => values.get(key) ?? null,
    key: index => [...values.keys()][index] ?? null,
    removeItem: key => { values.delete(key) },
    setItem: (key, value) => { values.set(key, String(value)) },
  }
  vi.stubGlobal('localStorage', storage)
})
afterEach(() => {
  while (cleanup.length) cleanup.pop()?.()
  vi.useRealTimers()
  localStorage.clear()
  vi.restoreAllMocks()
  vi.unstubAllGlobals()
})

function mount(request = vi.fn(async () => ({ ok: true, json: async () => ({ translatedText: 'Xin chào' }) }) as Response), accountId?: number) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('SpeechRecognition', FakeRecognition)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const render = (locale = 'vi') => act(() => root.render(
    <UiLocaleContext.Provider value={{ locale }}><AmbientInterpretation request={request} accountId={accountId} /></UiLocaleContext.Provider>,
  ))
  render()
  cleanup.push(() => { act(() => root.unmount()); host.remove() })
  const click = (text: string) => {
    const button = Array.from(host.querySelectorAll('button')).find(item => item.textContent?.trim() === text)
    expect(button).toBeDefined()
    act(() => button?.click())
  }
  return { host, request, click, render }
}

it('starts only on explicit action, waits before previewing partial speech, translates final speech and stops', async () => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'Date'] })
  const app = mount()
  expect(app.request).not.toHaveBeenCalled()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  const recognition = FakeRecognition.latest
  expect(recognition.start).toHaveBeenCalledOnce()
  expect(recognition.lang).toBe('en-US')
  await act(async () => recognition.emit('Hello', false))
  expect(app.request).not.toHaveBeenCalled()
  await act(async () => recognition.emit('Hello'))
  expect(app.request).toHaveBeenCalledWith('/api/translate', expect.objectContaining({
    method: 'POST', body: JSON.stringify({ text: 'Hello', target: 'vi' }),
  }))
  expect(app.host.textContent).toContain('Xin chào')
  app.click('Dừng nghe')
  expect(recognition.abort).toHaveBeenCalledOnce()
  recognition.emit('Ignored')
  expect(app.request).toHaveBeenCalledOnce()
  app.click('Xóa nội dung')
  expect(app.host.textContent).not.toContain('Xin chào')
})

it('keeps transcript when changing locale and uses translated labels in five locales', async () => {
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  await act(async () => FakeRecognition.latest.emit('Hello'))
  for (const [locale, label] of [['en', 'Stop listening'], ['zh', '停止聆听'], ['ja', '聞き取り停止'], ['ko', '듣기 중지']]) {
    app.render(locale)
    expect(app.host.textContent).toContain(label)
    expect(app.host.textContent).toContain('Xin chào')
  }
})

it('aborts recognition when leaving and never restarts it', () => {
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  const recognition = FakeRecognition.latest
  cleanup.pop()?.()
  expect(recognition.abort).toHaveBeenCalledOnce()
  expect(recognition.onend).toBeNull()
})
it('translates conversation turns in both directions without changing the language pair', async () => {
  const app = mount()
  app.click('Thủ công')
  app.click('Bạn')
  const self = FakeRecognition.latest
  expect(self.lang).toBe('vi-VN')
  expect(self.continuous).toBe(false)
  await act(async () => self.emit('Xin chào'))
  expect(app.request).toHaveBeenLastCalledWith('/api/translate', expect.objectContaining({body: JSON.stringify({text: 'Xin chào', target: 'en'})}))
  act(() => self.onend?.())
  app.click('Đối phương')
  const other = FakeRecognition.latest
  expect(other.lang).toBe('en-US')
  await act(async () => other.emit('Hello'))
  expect(app.request).toHaveBeenLastCalledWith('/api/translate', expect.objectContaining({body: JSON.stringify({text: 'Hello', target: 'vi'})}))
})

it('shows interim speech and does not translate the same final result twice', async () => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'Date'] })
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  const recognition = FakeRecognition.latest
  await act(async () => recognition.emit('Hello so far', false))
  expect(app.host.textContent).toContain('Hello so far')
  expect(app.request).not.toHaveBeenCalled()
  await act(async () => recognition.emit('Hello'))
  await act(async () => recognition.emit('Hello'))
  expect(app.request).toHaveBeenCalledOnce()
  expect(app.request).toHaveBeenCalledWith('/api/translate', expect.objectContaining({
    method: 'POST', body: JSON.stringify({ text: 'Hello', target: 'vi' }),
  }))
  expect(app.host.textContent).not.toContain('Hello so far')
})

it('queues one speculative translation at the interim debounce boundary', async () => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'Date'] })
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  await act(async () => FakeRecognition.latest.emit('Hello so far', false))

  await act(async () => { await vi.advanceTimersByTimeAsync(249) })
  expect(app.request).not.toHaveBeenCalled()
  await act(async () => { await vi.advanceTimersByTimeAsync(1) })
  expect(app.request).toHaveBeenCalledOnce()
  expect(app.request).toHaveBeenCalledWith('/api/translate', expect.objectContaining({
    method: 'POST', body: JSON.stringify({ text: 'Hello so far', target: 'vi' }),
  }))
})

it('stores text only on explicit save and restores saved history', async () => {
  const app = mount(undefined, 42)
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  await act(async () => FakeRecognition.latest.emit('Hello'))
  app.click('Dừng nghe')
  const key = 'chatnet.interpretation.history.42'
  expect(localStorage.getItem(key)).toBeNull()
  app.click('Lưu')
  expect(JSON.parse(localStorage.getItem(key)!)[0].segments[0].original).toBe('Hello')
  app.click('Xóa nội dung')
  expect(app.host.textContent).not.toContain('Xin chào')
  act(() => app.host.querySelector<HTMLButtonElement>('button[aria-label="Lịch sử"]')?.click())
  const restore = Array.from(app.host.querySelectorAll('button')).find(button => button.textContent?.includes(' · 1'))
  expect(restore).toBeDefined()
  act(() => restore?.click())
  expect(app.host.textContent).toContain('Xin chào')
})

it('opens caption and face-to-face views and returns without losing the conversation', async () => {
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  await act(async () => FakeRecognition.latest.emit('Hello'))
  app.click('Dừng nghe')
  act(() => app.host.querySelector<HTMLButtonElement>('button[aria-label="Toàn màn hình"]')?.click())
  expect(document.body.textContent).toContain('Xin chào')
  expect(document.body.classList.contains('interpretation-fullscreen-active')).toBe(true)
  act(() => document.body.querySelector<HTMLButtonElement>('button[aria-label="Đóng"]')?.click())
  expect(document.body.classList.contains('interpretation-fullscreen-active')).toBe(false)
  expect(app.host.textContent).toContain('Xin chào')
  app.click('Thủ công')
  app.click('Đối mặt')
  expect(document.body.querySelector('.rotate-180')).not.toBeNull()
  expect(document.body.classList.contains('interpretation-fullscreen-active')).toBe(true)
  act(() => document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' })))
  expect(document.body.classList.contains('interpretation-fullscreen-active')).toBe(false)
  expect(app.host.textContent).toContain('Xin chào')
})

it('stops the microphone before reading a translation aloud', async () => {
  const speak = vi.fn()
  const cancel = vi.fn()
  vi.stubGlobal('speechSynthesis', { speak, cancel })
  vi.stubGlobal('SpeechSynthesisUtterance', class { lang = ''; onend = null; onerror = null; constructor(public text: string) {} })
  const app = mount()
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  const recognition = FakeRecognition.latest
  await act(async () => recognition.emit('Hello'))
  app.click('Đọc bản dịch')
  expect(recognition.abort).toHaveBeenCalledOnce()
  expect(speak).toHaveBeenCalledWith(expect.objectContaining({ text: 'Xin chào', lang: 'vi-VN' }))
  expect(app.host.textContent).not.toContain('Dừng nghe')
  app.click('Dừng đọc')
  expect(cancel).toHaveBeenCalledOnce()
})
it('defaults to automatic two-way interpreting without starting the mic', () => {
  const app = mount()
  const auto = Array.from(app.host.querySelectorAll('button')).find(b => b.textContent?.trim() === 'Tự động hai chiều')
  expect(auto?.getAttribute('aria-pressed')).toBe('true')
  expect(app.host.textContent).toContain('Bắt đầu phiên dịch')
  expect(app.request).not.toHaveBeenCalled()
  app.click('Thủ công')
  app.click('Bạn')
  expect(FakeRecognition.latest.lang).toBe('vi-VN')
})

it('opens the language picker, searches accent-insensitively, and swaps duplicate selections', () => {
  const app = mount()
  act(() => app.host.querySelector<HTMLButtonElement>('button[aria-label^="Đối phương:"]')?.click())
  expect(document.querySelector('[role="dialog"]')).not.toBeNull()
  const input = document.querySelector<HTMLInputElement>('[role="dialog"] input')!
  act(() => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, 'tieng viet')
    input.dispatchEvent(new Event('input', { bubbles: true }))
  })
  const choices = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="dialog"] button[aria-pressed]'))
  expect(choices).toHaveLength(1)
  expect(choices[0].textContent).toContain('Tiếng Việt')
  act(() => choices[0].click())
  expect(document.querySelector('[role="dialog"]')).toBeNull()
  expect(app.host.querySelector('button[aria-label^="Đối phương:"]')?.textContent).toContain('Tiếng Việt')
  expect(app.host.querySelector('button[aria-label^="Bạn:"]')?.textContent).toContain('English')
  expect(app.request).not.toHaveBeenCalled()
})

it('calibrates two voices and does not translate an unknown speaker until assigned', async () => {
  vi.spyOn(ambientLive,'canUseAmbientLive').mockReturnValue(true)
  let session: Parameters<typeof ambientLive.startAmbientLive>[0] | undefined
  const stop = vi.fn()
  vi.spyOn(ambientLive,'startAmbientLive').mockImplementation(options => {session = options; return {stop}})
  const app = mount()
  expect(app.host.querySelector<HTMLInputElement>('input[type="checkbox"]')?.checked).toBe(true)
  app.click('Bắt đầu phiên dịch')
  expect(session?.speakerAware).toBe(true)
  act(() => {session?.onReady();session?.onCalibration?.('self')})
  expect(app.host.textContent).toContain('Bước 1/2')
  act(() => session?.onCalibration?.('other'))
  expect(app.host.textContent).toContain('Bước 2/2')
  act(() => session?.onCalibration?.('checking'))
  expect(app.host.textContent).toContain('Đang kiểm tra hai mẫu giọng')
  act(() => session?.onCalibration?.('uncertain'))
  expect(app.host.textContent).toContain('Chưa phân biệt rõ giọng')
  expect(stop).not.toHaveBeenCalled()
  act(() => session?.onCalibration?.('ready'))
  await act(async () => session?.onUtterance?.({type:'utterance',source:'vi',target:'en',text:'Chào bạn',speaker:'self'}))
  expect(app.request).toHaveBeenLastCalledWith('/api/translate', expect.objectContaining({body:JSON.stringify({text:'Chào bạn',target:'en'})}))
  await act(async () => session?.onUtterance?.({type:'utterance',source:'en',target:'vi',text:'Not sure',speaker:'unknown'}))
  expect(app.request).toHaveBeenCalledTimes(1)
  expect(app.host.textContent).toContain('Chưa xác định người nói')
  await act(async () => Array.from(app.host.querySelectorAll<HTMLButtonElement>('article button')).find(b=>b.textContent?.trim()==='Đối phương')?.click())
  expect(app.request).toHaveBeenLastCalledWith('/api/translate', expect.objectContaining({body:JSON.stringify({text:'Not sure',target:'vi'})}))
  expect(app.host.textContent).not.toContain('Chưa xác định người nói')
  expect(canDistinguishSpeakers('en','vi')).toBe(true)
  expect(canDistinguishSpeakers('zh-hant','en')).toBe(false)
  cleanup.pop()?.()
  expect(stop).toHaveBeenCalled()
})

it('keeps the microphone and tools outside the mobile content scroller', () => {
  const app = mount()
  const scroll = app.host.querySelector('[data-testid="interpretation-scroll"]')!
  const controls = app.host.querySelector('[data-testid="interpretation-controls"]')!
  expect(scroll).not.toBeNull()
  expect(controls).not.toBeNull()
  expect(scroll.querySelector('[role="log"]')).not.toBeNull()
  expect(scroll.querySelector('button[aria-label^="Đối phương:"]')).not.toBeNull()
  expect(scroll.contains(controls)).toBe(false)
  // Legacy mobile CSS hides every footer element at widths <= 640px.
  expect(controls.tagName).toBe("DIV")
  expect(controls.textContent).toContain('Bắt đầu phiên dịch')
  expect(controls.querySelector('button[aria-label="Lưu"]')).not.toBeNull()
})

it('preserves late text translations when a new realtime fragment arrives', async () => {
  vi.spyOn(ambientLive, 'canUseAmbientLive').mockReturnValue(true)
  let session: Parameters<typeof ambientLive.startAmbientLive>[0] | undefined
  vi.spyOn(ambientLive, 'startAmbientLive').mockImplementation(options => { session = options; return { stop: vi.fn() } })
  let finish!: (response: Response) => void
  const request = vi.fn(() => new Promise<Response>(resolve => { finish = resolve }))
  const app = mount(request)
  app.click('Lắng nghe')
  app.click('Bắt đầu nghe')
  act(() => FakeRecognition.latest.emit('Older utterance'))
  app.click('Dừng nghe')
  app.click('Tự động hai chiều')
  act(() => app.host.querySelector<HTMLInputElement>('input[type="checkbox"]')!.click())
  app.click('Bắt đầu phiên dịch')
  act(() => session?.onReady())
  await act(async () => finish({ ok: true, json: async () => ({ translatedText: 'Bản dịch trước' }) } as Response))
  act(() => session?.onFragment({ type: 'original', source: 'en', target: 'vi', text: 'New fragment' }))
  expect(app.host.textContent).toContain('Bản dịch trước')
  expect(app.host.textContent).toContain('New fragment')
  app.click('Dừng nghe')
  expect(app.host.textContent).toContain('Không dịch được đoạn này.')
  expect(app.host.querySelector('article:last-child')?.textContent).toContain('Thử lại')
})

it('ignores delayed callbacks after stopping or replacing a live session', () => {
  vi.spyOn(ambientLive, 'canUseAmbientLive').mockReturnValue(true)
  const sessions: Parameters<typeof ambientLive.startAmbientLive>[0][] = []
  vi.spyOn(ambientLive, 'startAmbientLive').mockImplementation(options => { sessions.push(options); return { stop: vi.fn() } })
  const app = mount()
  app.click('Bắt đầu phiên dịch')
  app.click('Hủy')
  app.click('Bắt đầu phiên dịch')
  act(() => { sessions[0].onReady(); sessions[0].onError(); sessions[0].onFragment({ type: 'original', source: 'en', target: 'vi', text: 'stale' }) })
  expect(app.host.textContent).not.toContain('stale')
  expect(app.host.textContent).toContain('Đang kết nối phiên dịch')
  act(() => sessions[1].onError('microphone_permission'))
  expect(app.host.textContent).toContain('Kiểm tra quyền micro')
  expect(app.host.textContent).toContain('Bắt đầu phiên dịch')
})

it('explains insecure HTTP microphone access at the fixed controls', () => {
  vi.stubGlobal('isSecureContext', false)
  vi.spyOn(ambientLive, 'canUseAmbientLive').mockReturnValue(true)
  const start = vi.spyOn(ambientLive, 'startAmbientLive')
  const app = mount()
  const controls = app.host.querySelector('[data-testid="interpretation-controls"]')!
  expect(controls.textContent).toContain('HTTPS hoặc localhost')
  const mic = Array.from(controls.querySelectorAll('button')).find(button => button.textContent?.trim() === 'Bắt đầu phiên dịch')
  expect(mic?.disabled).toBe(true)
  act(() => mic?.click())
  expect(start).not.toHaveBeenCalled()
})
