// @vitest-environment jsdom
import { act, StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import * as api from '../api/ambientLive'
import LiveInterpretationModal from './LiveInterpretationModal'
import InterpretationShortcut from './InterpretationShortcut'

const cleanup: (() => void)[] = []
afterEach(() => { while (cleanup.length) cleanup.pop()?.(); vi.restoreAllMocks(); vi.unstubAllGlobals() })
function mount(node: React.ReactNode) {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const setLocale = (locale: string) => act(() => root.render(<StrictMode><UiLocaleContext.Provider value={{ locale }}>{node}</UiLocaleContext.Provider></StrictMode>))
  setLocale('vi')
  const unmount = () => { act(() => root.unmount()); host.remove() }
  cleanup.push(unmount)
  return { host, setLocale }
}
const button = (name: string) => Array.from(document.querySelectorAll('button')).find(el => el.textContent?.trim() === name || el.getAttribute('aria-label') === name)!
const click = (name: string) => act(() => button(name).click())

it('starts one continuous bidirectional stream without calibration and preserves every fragment in strict mode', () => {
  vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
  const stop = vi.fn()
  let live!: Parameters<typeof api.startAmbientLive>[0]
  vi.spyOn(api, 'startAmbientLive').mockImplementation(options => { live = options; return { stop } })
  const onClose = vi.fn()
  mount(<LiveInterpretationModal request={vi.fn()} onClose={onClose}/>)
  expect(document.querySelectorAll('[role="dialog"]')).toHaveLength(1)
  expect(button('Bắt đầu phiên dịch')).toBeTruthy()
  expect(button('Thủ công')).toBeUndefined()
  expect(document.querySelector('input[type="checkbox"]')).toBeNull()
  click('Bắt đầu phiên dịch')
  expect(live.speakerAware).toBe(false)
  expect(live.source).toBe('en')
  expect(live.target).toBe('vi')
  act(() => {
    live.onReady()
    live.onFragment({ type:'original', source:'en', target:'vi', text:'Hello' })
    live.onFragment({ type:'translated', source:'en', target:'vi', text:'Xin chào' })
    live.onFragment({ type:'original', source:'vi', target:'en', text:'Cảm ơn' })
    live.onFragment({ type:'translated', source:'vi', target:'en', text:'Thank you' })
  })
  expect(Array.from(document.querySelectorAll('.live-interpretation-translation')).map(el => el.textContent)).toEqual(['Xin chào','Thank you'])
  expect(document.querySelectorAll('.live-language-button:disabled')).toHaveLength(2)
  click('Dừng nghe')
  expect(stop).toHaveBeenCalledOnce()
  act(() => live.onFragment({ type:'original', source:'en', target:'vi', text:'stale' }))
  expect(document.querySelector('[role="log"]')?.textContent).not.toContain('stale')
  click('Đóng')
  expect(onClose).toHaveBeenCalledOnce()
})

it('releases the microphone on pagehide and unmount and ignores stale callbacks', () => {
  vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
  const stop = vi.fn()
  const sessions: Parameters<typeof api.startAmbientLive>[0][] = []
  vi.spyOn(api, 'startAmbientLive').mockImplementation(options => { sessions.push(options); return { stop } })
  mount(<LiveInterpretationModal request={vi.fn()} onClose={vi.fn()}/>)
  click('Bắt đầu phiên dịch')
  act(() => window.dispatchEvent(new Event('pagehide')))
  expect(stop).toHaveBeenCalledOnce()
  click('Bắt đầu phiên dịch')
  act(() => { sessions[0].onReady(); sessions[0].onError() })
  expect(button('Hủy')).toBeTruthy()
  cleanup.pop()?.()
  expect(stop).toHaveBeenCalledTimes(2)
})

it('reconnects once after a live disconnect and cancels pending retry when closed', () => {
  vi.useFakeTimers()
  try {
    vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
    const stop = vi.fn()
    const sessions: Parameters<typeof api.startAmbientLive>[0][] = []
    vi.spyOn(api, 'startAmbientLive').mockImplementation(options => { sessions.push(options); return { stop } })
    mount(<LiveInterpretationModal request={vi.fn()} onClose={vi.fn()}/>)
    click('Bắt đầu phiên dịch')
    act(() => { sessions[0].onReady(); sessions[0].onError('provider_disconnected') })
    expect(button('Hủy')).toBeTruthy()
    act(() => vi.advanceTimersByTime(1200))
    expect(sessions).toHaveLength(2)
    act(() => { sessions[1].onReady(); sessions[1].onError('network_disconnected') })
    act(() => vi.advanceTimersByTime(3000))
    expect(sessions).toHaveLength(2)
    expect(document.querySelector('[role="alert"]')).toBeTruthy()
    click('Bắt đầu phiên dịch')
    act(() => { sessions[2].onReady(); sessions[2].onError('provider_disconnected') })
    click('Hủy')
    act(() => vi.advanceTimersByTime(3000))
    expect(sessions).toHaveLength(3)
  } finally { vi.useRealTimers() }
})

it('renews across four hours, keeps the display awake and releases it on stop', async () => {
  vi.useFakeTimers()
  try {
    const release = vi.fn().mockResolvedValue(undefined)
    const request = vi.fn().mockResolvedValue({release})
    vi.stubGlobal('navigator', Object.create(navigator, {wakeLock:{value:{request}},onLine:{value:true}}))
    vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
    const sessions: Parameters<typeof api.startAmbientLive>[0][] = []
    vi.spyOn(api, 'startAmbientLive').mockImplementation(options => { sessions.push(options); return { stop: vi.fn() } })
    mount(<LiveInterpretationModal request={vi.fn()} onClose={vi.fn()}/>)
    click('Bắt đầu phiên dịch')
    await act(async () => { await Promise.resolve() })
    for (let i = 0; i < 8; i++) {
      act(() => sessions[i].onReady())
      act(() => vi.advanceTimersByTime(30 * 60_000))
      act(() => sessions[i].onError('network_disconnected'))
      act(() => vi.advanceTimersByTime(1200))
      expect(sessions).toHaveLength(i + 2)
    }
    expect(request).toHaveBeenCalledTimes(1)
    act(() => sessions[8].onReady())
    click('Dừng nghe')
    expect(release).toHaveBeenCalledOnce()
  } finally { vi.useRealTimers() }
})

it('drags without opening the modal and opens on a subsequent click', () => {
  const onOpen = vi.fn(), onPosition = vi.fn()
  const {host} = mount(<InterpretationShortcut onOpen={onOpen} position={null} onPosition={onPosition}/>)
  const el = host.querySelector('button')!
  vi.spyOn(el, 'getBoundingClientRect').mockReturnValue({left:200,top:200,width:44,height:44,right:244,bottom:244,x:200,y:200,toJSON(){}} as DOMRect)
  const pointer = (type:string,x:number,y:number) => {
    const event = new MouseEvent(type,{bubbles:true,clientX:x,clientY:y,button:0})
    Object.defineProperties(event,{isPrimary:{value:true},pointerId:{value:1}})
    act(() => el.dispatchEvent(event))
  }
  pointer('pointerdown',210,210)
  pointer('pointermove',110,140)
  pointer('pointerup',110,140)
  act(() => el.dispatchEvent(new MouseEvent('click',{bubbles:true,detail:1})))
  expect(onPosition).toHaveBeenCalledWith({x:100,y:130})
  expect(onOpen).not.toHaveBeenCalled()
  pointer('pointerdown',110,140)
  pointer('pointerup',110,140)
  act(() => el.dispatchEvent(new MouseEvent('click',{bubbles:true,detail:1})))
  expect(onOpen).toHaveBeenCalledOnce()
})

it('shows flags, searches languages without a second modal, and keeps the language pair distinct', () => {
  vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
  mount(<LiveInterpretationModal request={vi.fn()} onClose={vi.fn()}/>)
  const source = () => document.querySelector<HTMLButtonElement>('[data-testid="live-language-source"]')!
  const target = () => document.querySelector<HTMLButtonElement>('[data-testid="live-language-target"]')!
  expect(source().textContent).toContain('🇺🇸')
  expect(target().textContent).toContain('🇻🇳')
  act(() => source().click())
  expect(document.querySelectorAll('[role="dialog"]')).toHaveLength(1)
  const japanese = Array.from(document.querySelectorAll<HTMLButtonElement>('.live-language-options button')).find(el => el.textContent?.includes('日本語'))!
  act(() => japanese.click())
  expect(source().textContent).toContain('🇯🇵')
  expect(document.querySelector('.live-language-picker')).toBeNull()
  act(() => target().click())
  act(() => Array.from(document.querySelectorAll<HTMLButtonElement>('.live-language-options button')).find(el => el.textContent?.includes('日本語'))!.click())
  expect(target().textContent).toContain('🇯🇵')
  expect(source().textContent).toContain('🇻🇳')
})

it('enables translated audio by default, supports mute and ignores speaking callbacks after stop', () => {
  vi.spyOn(api, 'canUseAmbientLive').mockReturnValue(true)
  const stop = vi.fn(), setAudioEnabled = vi.fn()
  let live!: Parameters<typeof api.startAmbientLive>[0]
  vi.spyOn(api, 'startAmbientLive').mockImplementation(options => { live = options; return { stop, setAudioEnabled } })
  const { setLocale } = mount(<LiveInterpretationModal request={vi.fn()} onClose={vi.fn()}/>)
  const toggle = button('Âm thanh bản dịch')
  expect(toggle.getAttribute('aria-pressed')).toBe('true')
  click('Bắt đầu phiên dịch')
  expect(live.audio).toBe(true)
  expect(setAudioEnabled).toHaveBeenLastCalledWith(true)
  act(() => { live.onReady(); live.onSpeaking?.(true) })
  for (const [locale, label] of Object.entries({ en: 'Playing translation', zh: '正在播放译文', ja: '翻訳音声を再生中', ko: '번역 음성 재생 중', vi: 'Đang phát bản dịch' })) {
    setLocale(locale)
    expect(document.querySelector('[role="status"]')?.textContent).toBe(label)
  }
  expect(stop).not.toHaveBeenCalled()
  act(() => toggle.click())
  expect(setAudioEnabled).toHaveBeenLastCalledWith(false)
  expect(toggle.getAttribute('aria-pressed')).toBe('false')
  click('Dừng nghe')
  act(() => live.onSpeaking?.(true))
  expect(document.querySelector('[role="status"]')?.textContent).toBe('Sẵn sàng phiên dịch')
})