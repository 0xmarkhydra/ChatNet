// @vitest-environment jsdom
import { afterEach, expect, it, vi } from 'vitest'
import { applyLiveFragment, startAmbientLive, type LiveSegment } from './ambientLive'

it('updates both language directions independently and incrementally', () => {
  let segments: LiveSegment[] = []
  const open = new Map<string, number>()
  let id = 0
  const update = (type: 'original' | 'translated' | 'boundary', source: string, target: string, text = '', finished = false) => {
    segments = applyLiveFragment(segments, { type, source, target, text, finished }, open, () => ++id, 'vi')
  }
  update('original','vi','en','Xin')
  update('translated','vi','en','Hello')
  update('original','en','vi','How are you?')
  update('translated','en','vi','Bạn khỏe')
  update('original','vi','en',' chào')
  update('translated','en','vi',' không?',true)
  expect(segments).toEqual([
    {id:1, source:'vi',target:'en',side:'self',attribution:'language',original:'Xin chào',translation:'Hello'},
    {id:2, source:'en',target:'vi',side:'other',attribution:'language',original:'How are you?',translation:'Bạn khỏe không?'},
  ])
  update('boundary','vi','en')
  update('original','vi','en','Cảm ơn')
  expect(segments[2].id).toBe(3)
})

afterEach(() => { vi.restoreAllMocks(); vi.unstubAllGlobals() })

function mockAudio(resume: () => Promise<void> = async () => {}) {
  const close = vi.fn(async () => {})
  const addModule = vi.fn(async () => {})
  vi.stubGlobal('AudioContext', class {
    resume = resume
    close = close
    audioWorklet = { addModule }
  })
  const getUserMedia = vi.fn()
  vi.stubGlobal('navigator', { mediaDevices: { getUserMedia } })
  const options = { request: vi.fn(), source: 'en', target: 'vi', onReady: vi.fn(), onFragment: vi.fn(), onError: vi.fn() }
  return { close, addModule, getUserMedia, options }
}

it('does not acquire the microphone after cancellation during audio resume', async () => {
  let resume!: () => void
  const mock = mockAudio(() => new Promise<void>(resolve => { resume = resolve }))
  const session = startAmbientLive(mock.options)
  session.stop()
  resume()
  await Promise.resolve()
  await Promise.resolve()
  expect(mock.getUserMedia).not.toHaveBeenCalled()
  expect(mock.options.request).not.toHaveBeenCalled()
  expect(mock.close).toHaveBeenCalledOnce()
  expect(mock.options.onError).not.toHaveBeenCalled()
})

it('releases a microphone granted after the user cancels', async () => {
  const mock = mockAudio()
  const stop = vi.fn()
  let grant!: (stream: unknown) => void
  mock.getUserMedia.mockImplementation(() => new Promise(resolve => { grant = resolve }))
  const session = startAmbientLive(mock.options)
  await vi.waitFor(() => expect(mock.getUserMedia).toHaveBeenCalledOnce())
  session.stop()
  grant({ getTracks: () => [{ stop }] })
  await vi.waitFor(() => expect(stop).toHaveBeenCalledOnce())
  expect(mock.addModule).not.toHaveBeenCalled()
  expect(mock.options.request).not.toHaveBeenCalled()
})

it('reports a refused microphone permission and closes the audio context', async () => {
  const mock = mockAudio()
  mock.getUserMedia.mockRejectedValue(new DOMException('Denied', 'NotAllowedError'))
  startAmbientLive(mock.options)
  await vi.waitFor(() => expect(mock.options.onError).toHaveBeenCalledWith('microphone_permission'))
  expect(mock.close).toHaveBeenCalledOnce()
  expect(mock.options.request).not.toHaveBeenCalled()
})
