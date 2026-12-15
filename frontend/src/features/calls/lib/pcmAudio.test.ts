import { readFileSync } from 'node:fs'
import { runInNewContext } from 'node:vm'
import { expect, it, vi } from 'vitest'
import { decodeTranslatedPCM, translatedSampleRate } from './pcmAudio'

it('shares validated little-endian PCM decoding with in-call translation', () => {
  expect(translatedSampleRate).toBe(24000)
  expect(Array.from(decodeTranslatedPCM('AQI=')!)).toEqual([1, 2])
  expect(decodeTranslatedPCM('AQ==')).toBeNull()
  expect(decodeTranslatedPCM('!bad')).toBeNull()
})

it.each([44100, 48000])('preserves 100ms call capture and emits 40ms ambient frames at %s Hz', rate => {
  type Capture = { port: { postMessage: ReturnType<typeof vi.fn> }; process: (inputs: Float32Array[][], outputs: Float32Array[][]) => boolean }
  let Processor!: new (options?: object) => Capture
  runInNewContext(readFileSync(new URL('../../../../public/call-audio-processor.js', import.meta.url), 'utf8'), {
    sampleRate: rate,
    AudioWorkletProcessor: class { port = { postMessage: vi.fn() } },
    registerProcessor: (_name: string, ctor: typeof Processor) => { Processor = ctor },
  })
  for (const samples of [1600, 640]) {
    const processor = new Processor(samples === 640 ? {processorOptions:{frameSamples:640}} : undefined)
    // One second of microphone samples, in 128-sample render quanta.
    for (let i = 0; i < rate; i += 128) {
      processor.process([[new Float32Array(Math.min(128, rate-i)).fill(0.25)]], [[new Float32Array(128)]])
    }
    const frames = processor.port.postMessage.mock.calls
    expect(frames.length).toBeGreaterThanOrEqual(16000 / samples - 1)
    expect(frames.every(call => call[0].byteLength === samples * 2)).toBe(true)
  }
})
