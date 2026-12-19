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

it.each([true, false])('blocks speaker feedback and resumes every turn with AEC=%s', async (aec) => {
  let ws!: { readyState: number; bufferedAmount: number; onopen: () => void; onmessage: (event: {data:string}) => void; send: ReturnType<typeof vi.fn> }
  let context!: { currentTime: number }
  const capture = { port: { onmessage: null as null | ((event: {data:ArrayBuffer})=>void) }, connect: vi.fn(), disconnect: vi.fn() }
  const player = { port: { onmessage: null as null | ((event: {data: {type:string;sequence:number}})=>void), postMessage: vi.fn() }, connect: vi.fn(), disconnect: vi.fn() }
  vi.stubGlobal('WebSocket', class {
    static OPEN = 1; static CLOSING = 2
    readyState = 1; bufferedAmount = 0; send = vi.fn(); close = vi.fn()
    constructor() { ws = this as unknown as typeof ws }
  })
  vi.stubGlobal('AudioWorkletNode', class { constructor(_audio: unknown, name: string) { return name === 'ambient-interpretation-playback' ? player : capture } })
  vi.stubGlobal('AudioContext', class {
    currentTime = 0; destination = {}; resume = vi.fn(async()=>{}); close = vi.fn(async()=>{})
    audioWorklet = { addModule: vi.fn(async()=>{}) }
    constructor() { context = this }
    createMediaStreamSource() { return {connect:vi.fn(),disconnect:vi.fn()} }
    createGain() { return {gain:{value:1},connect:vi.fn(),disconnect:vi.fn()} }
  })
  const track = {stop:vi.fn(),addEventListener:vi.fn(),getSettings:()=>({echoCancellation:aec})}
  vi.stubGlobal('navigator',{mediaDevices:{getUserMedia:vi.fn(async()=>({getTracks:()=>[track],getAudioTracks:()=>[track]}))}})
  if (aec) {
    vi.stubGlobal('SpeechSynthesisUtterance', class {})
    vi.stubGlobal('speechSynthesis', {getVoices: () => ['en-US','vi-VN'].map(lang => ({lang, localService:true}))})
  }
  const onSpeaking = vi.fn(), onError = vi.fn()
  const session = startAmbientLive({request:vi.fn(async()=>new Response(JSON.stringify({ticket:'ticket'}))),source:'en',target:'vi',audio:true,onReady:vi.fn(),onFragment:vi.fn(),onError,onSpeaking})
  await vi.waitFor(()=>expect(ws).toBeDefined())
  ws.onopen()
  expect(ws.send).toHaveBeenCalledWith(JSON.stringify({ticket:'ticket',audio:true,strictDirection:true,detectLanguage:true,...(aec ? {deviceSpeech:true} : {})}))
  const receive = (value:object) => ws.onmessage({data:JSON.stringify(value)})
  receive({type:'ready',audio:true,detectLanguage:true,synthesized:true})
  const frame = new Uint8Array([1,0]).buffer
  ws.bufferedAmount = 65000
  const sentBefore = ws.send.mock.calls.length
  capture.port.onmessage?.({data:frame})
  expect(ws.send.mock.calls.length).toBe(sentBefore)
  expect(onError).not.toHaveBeenCalled()
  ws.bufferedAmount = 0
  capture.port.onmessage?.({data:frame})
  expect(ws.send).toHaveBeenLastCalledWith(frame)
  receive({type:'audio',source:'en',target:'vi',data:'AQI='})
  receive({type:'audio',source:'vi',target:'en',data:'AQI='})
  receive({type:'audio',source:'ja',target:'en',data:'AQI='})
  expect(player.port.postMessage).toHaveBeenCalledTimes(1)
  receive({type:'boundary',source:'en',target:'vi'})
  receive({type:'boundary',source:'vi',target:'en'})
  expect(player.port.postMessage).toHaveBeenLastCalledWith({type:'end',sequence:1})
  expect(onSpeaking).toHaveBeenLastCalledWith(true)
  capture.port.onmessage?.({data:frame})
  expect(Array.from(new Uint8Array(ws.send.mock.calls.at(-1)![0] as ArrayBuffer))).toEqual([0,0])
  player.port.onmessage?.({data:{type:'idle',sequence:1}})
  expect(player.port.postMessage.mock.calls.map(call=>[call[0].type,call[0].sequence])).toEqual([['audio',1],['end',1],['audio',2],['end',2]])
  expect(onSpeaking).toHaveBeenLastCalledWith(true)
  context.currentTime = 1
  player.port.onmessage?.({data:{type:'idle',sequence:2}})
  expect(onSpeaking).toHaveBeenLastCalledWith(true)
  capture.port.onmessage?.({data:frame})
  expect(Array.from(new Uint8Array(ws.send.mock.calls.at(-1)![0] as ArrayBuffer))).toEqual([0,0])
  context.currentTime = 1.5
  capture.port.onmessage?.({data:frame})
  expect(ws.send).toHaveBeenLastCalledWith(frame)
  expect(onSpeaking).toHaveBeenLastCalledWith(false)
  receive({type:'audio',source:'en',target:'vi',data:'AQI='})
  session.setAudioEnabled?.(false)
  expect(player.port.postMessage).toHaveBeenLastCalledWith({type:'reset',sequence:4})
  receive({type:'audio',source:'en',target:'vi',data:'AQI='})
  expect(player.port.postMessage).toHaveBeenCalledTimes(6)
  session.setAudioEnabled?.(true)
  receive({type:'audio',source:'en',target:'vi',data:'AQI='})
  player.port.onmessage?.({data:{type:'overflow',sequence:5}})
  expect(onError).not.toHaveBeenCalled()
  receive({type:'audio',source:'en',target:'vi',data:'AQI='})
  expect(player.port.postMessage.mock.calls.at(-1)?.[0].type).toBe('audio')
  // Six alternating genuine utterances; simulated microphone echo is never sent.
  for (let turn = 0; turn < 6; turn++) {
    const source = turn % 2 ? 'en' : 'vi', target = turn % 2 ? 'vi' : 'en'
    const seq = player.port.postMessage.mock.calls.at(-1)?.[0].sequence
    player.port.onmessage?.({data:{type:'idle',sequence:seq}})
    context.currentTime += 0.6
    capture.port.onmessage?.({data:frame})
    expect(ws.send).toHaveBeenLastCalledWith(frame)
    receive({type:'audio',source,target,data:'AQI='})
    capture.port.onmessage?.({data:frame})
    expect(Array.from(new Uint8Array(ws.send.mock.calls.at(-1)![0] as ArrayBuffer))).toEqual([0,0])
    receive({type:'boundary',source,target})
  }
  // A long human utterance must not be cut short by the first translated word.
  const lastSequence = player.port.postMessage.mock.calls.at(-1)?.[0].sequence
  player.port.onmessage?.({data:{type:'idle',sequence:lastSequence}})
  context.currentTime += 0.6
  const voice = new Int16Array(640).fill(4000).buffer
  const silence = new ArrayBuffer(1280)
  capture.port.onmessage?.({data:voice})
  expect(ws.send).toHaveBeenLastCalledWith(voice)
  const beforeEarlyAudio = player.port.postMessage.mock.calls.length
  receive({type:'audio',source:'vi',target:'en',data:'AQI='})
  for (let i = 0; i < 100; i++) {
    context.currentTime += 0.04
    capture.port.onmessage?.({data:voice})
    expect(ws.send).toHaveBeenLastCalledWith(voice)
  }
  receive({type:'audio',source:'vi',target:'en',data:'AwQ='})
  receive({type:'boundary',source:'vi',target:'en'})
  expect(player.port.postMessage).toHaveBeenCalledTimes(beforeEarlyAudio)
  const background = new Int16Array(640).fill(500).buffer
  for (let i = 0; i < 6; i++) capture.port.onmessage?.({data:background})
  expect(player.port.postMessage).toHaveBeenCalledTimes(beforeEarlyAudio)
  capture.port.onmessage?.({data:background})
  expect(player.port.postMessage.mock.calls.slice(beforeEarlyAudio).map(call=>call[0].type)).toEqual(['audio','audio','end'])
  capture.port.onmessage?.({data:voice})
  expect(new Uint8Array(ws.send.mock.calls.at(-1)![0] as ArrayBuffer).every(v=>v===0)).toBe(true)
  capture.port.onmessage?.({data:silence})
  expect(onSpeaking).toHaveBeenLastCalledWith(true)
  // Two more people have already spoken, one in each language.
  receive({type:'audio',source:'en',target:'vi',data:'BQY='})
  receive({type:'boundary',source:'en',target:'vi'})
  receive({type:'audio',source:'vi',target:'en',data:'Bwg='})
  receive({type:'boundary',source:'vi',target:'en'})
  const reply = [voice, voice.slice(0), voice.slice(0)]
  for (const data of reply) capture.port.onmessage?.({data})
  expect(onSpeaking).toHaveBeenLastCalledWith(!aec)
  if (aec) {
    expect(player.port.postMessage.mock.calls.at(-1)?.[0].type).toBe('reset')
    expect(ws.send.mock.calls.slice(-3).map(([data]) => data)).toEqual(reply)
    const reset = player.port.postMessage.mock.calls.length
    for (let i = 0; i < 17; i++) capture.port.onmessage?.({data:silence})
    const second = player.port.postMessage.mock.calls[reset]?.[0]
    expect(second?.type).toBe('audio')
    expect([...new Uint8Array(second.pcm)]).toEqual([5,6])
    player.port.onmessage?.({data:{type:'idle',sequence:second.sequence}})
    const third = player.port.postMessage.mock.calls[reset+2]?.[0]
    expect([...new Uint8Array(third.pcm)]).toEqual([7,8])
    expect(player.port.postMessage.mock.calls.slice(reset).map(([msg])=>msg.type)).toEqual(['audio','end','audio','end'])
  } else {
    expect(ws.send).toHaveBeenLastCalledWith(silence)
  }
  if (aec) {
    const speak = vi.fn(), cancel = vi.fn()
    vi.stubGlobal('speechSynthesis', {speak, cancel})
    vi.stubGlobal('SpeechSynthesisUtterance', class { constructor(public text: string) {} })
    const now = vi.spyOn(performance, 'now').mockReturnValue(10000)
    const seq = player.port.postMessage.mock.calls.at(-1)?.[0].sequence
    player.port.onmessage?.({data:{type:'idle',sequence:seq}})
    context.currentTime += 1
    receive({type:'translated',source:'en',target:'vi',text:'Cà phê đen',finished:true})
    receive({type:'read',source:'en',target:'vi',text:'Cà phê đen',voice:'Charon'})
    now.mockReturnValue(14000)
    capture.port.onmessage?.({data:voice})
    expect(speak).not.toHaveBeenCalled()
    for (let i = 0; i < 17; i++) capture.port.onmessage?.({data:silence})
    expect(speak).toHaveBeenCalledOnce()
    expect(speak.mock.calls[0][0]).toMatchObject({text:'Cà phê đen',lang:'vi-VN',pitch:0.75,voice:{lang:'vi-VN'}})
    const count = player.port.postMessage.mock.calls.length
    capture.port.onmessage?.({data:silence})
    expect(player.port.postMessage).toHaveBeenCalledTimes(count)
    speak.mock.calls[0][0].onend()
    context.currentTime += 1
    receive({type:'translated',source:'en',target:'vi',text:'Trà nóng',finished:true})
    receive({type:'audio',source:'en',target:'vi',data:'AQI='})
    expect(player.port.postMessage).toHaveBeenCalledTimes(count + 1)
    player.port.onmessage?.({data:{type:'idle',sequence:player.port.postMessage.mock.calls.at(-1)?.[0].sequence}})
    context.currentTime += 1
    now.mockReturnValue(18000)
    capture.port.onmessage?.({data:silence})
    expect(speak).toHaveBeenCalledOnce()
    receive({type:'read',source:'vi',target:'en',text:'Coffee'})
    now.mockReturnValue(22000)
    capture.port.onmessage?.({data:silence})
    session.stop()
    expect(cancel).toHaveBeenCalledOnce()
  }
  session.stop()
  expect(onError).not.toHaveBeenCalled()
})