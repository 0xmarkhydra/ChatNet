import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import { expect, it, vi } from 'vitest'

const script = readFileSync(new URL('../../../../public/ambient-interpretation-playback.js', import.meta.url), 'utf8')
type Player = { port: { onmessage: (event: {data: object}) => void; postMessage: ReturnType<typeof vi.fn> }; process: (inputs: unknown[], outputs: Float32Array[][]) => boolean }

function harness(rate: number) {
  let Processor!: new () => Player
  runInNewContext(script, {
    sampleRate: rate,
    AudioWorkletProcessor: class { port = { postMessage: vi.fn() } },
    registerProcessor: (_name: string, ctor: new () => Player) => { Processor = ctor },
  })
  const player = new Processor()
  const send = (data: object) => player.port.onmessage({data})
  const render = (frames: number) => {
    const output = new Float32Array(frames)
    player.process([], [[output]])
    return output
  }
  const pcm = (start: number, frames: number) => {
    const buffer = new ArrayBuffer(frames * 2)
    const view = new DataView(buffer)
    for (let i = 0; i < frames; i++) view.setInt16(i * 2, Math.round(30000 * Math.sin(2 * Math.PI * 440 * (start+i) / 24000)), true)
    return buffer
  }
  return {player, send, render, pcm}
}

it.each([44100, 48000])('preserves continuous PCM across irregular packet arrivals at %s Hz', rate => {
  const whole = harness(rate), split = harness(rate)
  whole.send({type:'audio', sequence:1, pcm:whole.pcm(0,14400)})
  split.send({type:'audio', sequence:1, pcm:split.pcm(0,4800)})
  expect(split.render(Math.round(rate*0.12))).toEqual(whole.render(Math.round(rate*0.12)))
  split.send({type:'audio', sequence:2, pcm:split.pcm(4800,4800)})
  expect(split.render(Math.round(rate*0.18))).toEqual(whole.render(Math.round(rate*0.18)))
  split.send({type:'audio', sequence:3, pcm:split.pcm(9600,4800)})
  const actual = split.render(Math.round(rate*0.35))
  expect(actual).toEqual(whole.render(Math.round(rate*0.35)))
  expect(Math.max(...actual.map(Math.abs))).toBeLessThan(0.85)
  expect(split.player.port.postMessage).not.toHaveBeenCalledWith({type:'idle',sequence:3})
  split.send({type:'end',sequence:3})
  split.render(128)
  expect(split.player.port.postMessage).toHaveBeenCalledWith({type:'idle',sequence:3})
})

it('buffers small fragments, plays short utterances and clears queued audio on mute', () => {
  const h = harness(48000)
  h.send({type:'audio',sequence:1,pcm:h.pcm(0,1200)})
  expect(h.render(4800).every(v=>v===0)).toBe(true)
  expect(h.render(8000).some(v=>v!==0)).toBe(true)
  h.send({type:'audio',sequence:2,pcm:h.pcm(0,4800)})
  h.render(128)
  h.send({type:'reset',sequence:3})
  expect(h.render(12000).every(v=>v===0)).toBe(true)
  expect(h.player.port.postMessage).not.toHaveBeenCalledWith({type:'idle',sequence:2})
})

it('re-buffers after a short packet starvation without toggling idle between fragments', () => {
  const h = harness(48000)
  h.send({type:'audio',sequence:1,pcm:h.pcm(0,4800)})
  h.render(11040)
  expect(h.player.port.postMessage).not.toHaveBeenCalledWith({type:'idle',sequence:1})
  h.send({type:'audio',sequence:2,pcm:h.pcm(4800,1200)})
  expect(h.render(4800).every(v=>v===0)).toBe(true)
  h.send({type:'end',sequence:2})
  expect(h.render(4800).some(v=>v!==0)).toBe(true)
  expect(h.player.port.postMessage).toHaveBeenCalledWith({type:'idle',sequence:2})
})

it('fails explicitly rather than accumulating unbounded audio', () => {
  const h = harness(48000)
  h.send({type:'audio',sequence:1,pcm:new ArrayBuffer((24000*60+1)*2)})
  expect(h.player.port.postMessage).toHaveBeenCalledWith({type:'overflow'})
})