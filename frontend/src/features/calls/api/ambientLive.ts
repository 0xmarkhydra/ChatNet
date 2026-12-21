import { API } from '@/shared/lib/config'
import { interpretationLanguages } from '../lib/interpretationLanguages'
import type { CallRequest } from '../lib/calls'
import { decodeTranslatedPCM, translatedSampleRate } from '../lib/pcmAudio'

export type SpeakerSide = 'self' | 'other' | 'unknown'
export type CalibrationPhase = 'self' | 'other' | 'checking' | 'ready' | 'uncertain'
export type SpeakerUtterance = { type: 'utterance'; source: string; target: string; text: string; speaker: SpeakerSide }
export type LiveFragment = { type: 'original' | 'translated' | 'boundary'; source: string; target: string; text?: string; finished?: boolean }
export type LiveSegment = { id: number; source: string; target: string; original: string; translation?: string; side: SpeakerSide; attribution?: 'voice' | 'language' }

export function applyLiveFragment(items: LiveSegment[], fragment: LiveFragment, open: Map<string, number>, nextId: () => number, ownLanguage: string): LiveSegment[] {
  const key = fragment.target
  if (fragment.type === 'boundary') { open.delete(key); return items }
  if (typeof fragment.text !== 'string' || !fragment.text) return items
  let id = open.get(key)
  let current = items.find(item => item.id === id)
  // Keep continuously updated transcript blocks bounded. The provider's input
  // and output transcription are independent, not exact word alignments.
  if (!current || (current.original.length + (current.translation?.length ?? 0)) > 1600) {
    id = nextId()
    current = { id, source: fragment.source, target: fragment.target, original: '', side: fragment.source === ownLanguage ? 'self' : 'other', attribution: 'language' }
    open.set(key, id)
    items = [...items.slice(-49), current]
  }
  const updated = fragment.type === 'original'
    ? { ...current, original: current.original + fragment.text }
    : { ...current, translation: (current.translation ?? '') + fragment.text }
  if (fragment.type === 'translated' && fragment.finished) open.delete(key)
  return items.map(item => item.id === id ? updated : item)
}

export function canUseAmbientLive() {
  return typeof navigator !== 'undefined' && typeof AudioContext !== 'undefined' && typeof AudioWorkletNode !== 'undefined' && typeof WebSocket !== 'undefined' && Boolean(navigator.mediaDevices?.getUserMedia)
}

export function startAmbientLive(options: {
  request: CallRequest; source: string; target: string; onReady: () => void;
  onFragment: (fragment: LiveFragment) => void; onError: (code?: string) => void;
  audio?: boolean; onSpeaking?: (speaking: boolean) => void; onAudioUnavailable?: () => void;
  speakerAware?: boolean; onCalibration?: (phase: CalibrationPhase) => void; onUtterance?: (utterance: SpeakerUtterance) => void
}): { stop: () => void; setAudioEnabled?: (enabled: boolean) => void } {
  const controller = new AbortController()
  let disposed = false
  let socket: WebSocket | undefined
  let stream: MediaStream | undefined
  let audio: AudioContext | undefined
  let sourceNode: MediaStreamAudioSourceNode | undefined
  let capture: AudioWorkletNode | undefined
  let silent: GainNode | undefined
  let timer: ReturnType<typeof setTimeout> | undefined
  let enabled = options.audio === true
  let playbackUntil = 0
  let speaking = false
  let playbackActive = false
  const pauseMs = 280
  let speechQuietMs = pauseMs
  let recentPeak = 0
  let playbackWatchdog: ReturnType<typeof setTimeout> | undefined
  let playbackDeadline = 0
  let deferred: { direction: string; pcm?: Uint8Array }[] = []
  let deferredBytes = 0
  let synthesized = false
  let reading: SpeechSynthesisUtterance | undefined
  const pending: { direction: string; text: string; voice?: string }[] = []
  const localVoices = new Map<string, SpeechSynthesisVoice>()
  let interrupted: string | undefined
  let congestedSince: number | undefined
  let audioFailed = false
  let player: AudioWorkletNode | undefined
  let sequence = 0
  let activeDirection: string | undefined
  let activeEnded = false
  let waiting: { direction: string; pcm?: Uint8Array }[] = []
  let waitingBytes = 0
  const setSpeaking = (value: boolean) => {
    if (speaking !== value) { speaking = value; options.onSpeaking?.(value) }
  }
  const acousticTail = () => audio ? audio.currentTime + 0.45 + Math.min(0.35, Math.max(0, audio.outputLatency || 0, audio.baseLatency || 0)) : 0
  const cancelPlayback = (yieldToSpeaker = false) => {
    clearTimeout(playbackWatchdog)
    playbackDeadline = 0
    if (reading) {
      reading = undefined
      window.speechSynthesis.cancel()
    }
    if (!yieldToSpeaker) pending.length = 0
    // Stop only the current voice. Other participants may already be queued.
    if (yieldToSpeaker) {
      interrupted = activeEnded ? undefined : activeDirection
      deferred.push(...waiting)
      deferredBytes += waitingBytes
    } else {
      deferred = []
      deferredBytes = 0
    }
    waiting = []
    waitingBytes = 0
    activeDirection = undefined
    activeEnded = false
    player?.port.postMessage({ type: 'reset', sequence: ++sequence })
    if (playbackActive || speaking) playbackUntil = acousticTail()
    playbackActive = false
    if (disposed) setSpeaking(false)
  }
  const readMissing = () => {
    const next = pending[0]
    if (!next || playbackActive || speechQuietMs < pauseMs || disposed || !enabled) return
    pending.shift()
    if (!window.speechSynthesis || typeof SpeechSynthesisUtterance === 'undefined') {
      options.onAudioUnavailable?.()
      return
    }
    const utterance = new SpeechSynthesisUtterance(next.text)
    utterance.lang = interpretationLanguages[next.direction]?.[0] ?? next.direction
    utterance.voice = localVoices.get(next.direction) ?? null
    // Device voices vary by OS. Keep the speaker registers distinct.
    utterance.pitch = next.voice === 'Charon' ? 0.75 : next.voice === 'Puck' ? 0.9 : next.voice === 'Aoede' ? 1.2 : 1
    reading = utterance
    playbackActive = true
    setSpeaking(true)
    const finish = (failed: boolean) => {
      if (reading !== utterance) return
      reading = undefined
      clearTimeout(playbackWatchdog)
      playbackActive = false
      playbackUntil = acousticTail()
      if (failed) options.onAudioUnavailable?.()
    }
    utterance.onend = () => finish(false)
    utterance.onerror = () => finish(true)
    playbackWatchdog = setTimeout(() => {
      if (reading === utterance) { finish(true); window.speechSynthesis.cancel() }
    }, 30000)
    try { window.speechSynthesis.speak(utterance) } catch { finish(true) }
  }
  const emitPCM = (pcm: Uint8Array) => {
    playbackActive = true
    setSpeaking(true)
    const durationMs = pcm.byteLength / (translatedSampleRate * 2) * 1000
    playbackDeadline = Math.max(performance.now(), playbackDeadline) + durationMs
    clearTimeout(playbackWatchdog)
    // A lost worklet idle acknowledgement must never lock the microphone forever.
    playbackWatchdog = setTimeout(() => { if (!disposed && playbackActive) cancelPlayback() }, Math.max(0, playbackDeadline - performance.now()) + 2500)
    player?.port.postMessage({ type: 'audio', sequence: ++sequence, pcm: pcm.buffer }, [pcm.buffer])
  }
  const finishDirection = () => {
    activeEnded = true
    player?.port.postMessage({ type: 'end', sequence })
  }
  const enqueuePCM = (direction: string, pcm: Uint8Array) => {
    if (!activeDirection) { activeDirection = direction; activeEnded = false }
    if (activeDirection === direction && !activeEnded) { emitPCM(pcm); return }
    // Never interleave PCM from the two provider sockets on a single audio clock.
    if (waitingBytes + pcm.byteLength > translatedSampleRate * 2 * 60 || waiting.length >= 4096) { cancelPlayback(); return }
    waiting.push({ direction, pcm })
    waitingBytes += pcm.byteLength
  }
  const boundary = (direction: string) => {
    if (activeDirection === direction && !activeEnded) finishDirection()
    else if (waiting.filter(item => item.direction === direction).at(-1)?.pcm && waiting.length < 4096) waiting.push({ direction })
  }
  const play = (direction: string, data: string) => {
    if (direction === interrupted || !enabled || !player || audioFailed) return
    const pcm = decodeTranslatedPCM(data)
    if (!pcm) return
    if (reading || !playbackActive && (speechQuietMs < pauseMs || deferred.length > 0)) {
      // Preserve the rest of the human utterance, even when the provider starts
      // producing its first translated word before the human finishes speaking.
      if (deferredBytes + pcm.byteLength > translatedSampleRate * 2 * 60 || deferred.length >= 4096) {
        audioFailed = true; cancelPlayback(); options.onAudioUnavailable?.(); return
      }
      deferred.push({ direction, pcm }); deferredBytes += pcm.byteLength
      return
    }
    enqueuePCM(direction, pcm)
  }
  const flushDeferred = () => {
    const batch = deferred.splice(0)
    deferredBytes = 0
    for (const item of batch) {
      if (item.pcm) enqueuePCM(item.direction, item.pcm)
      else boundary(item.direction)
    }
  }
  const advancePlayback = () => {
    activeDirection = waiting[0]?.direction
    activeEnded = false
    if (!activeDirection) return false
    // Keep packets in their per-direction order up to the next boundary.
    for (let i = 0; i < waiting.length;) {
      if (waiting[i].direction !== activeDirection) { i++; continue }
      const [item] = waiting.splice(i, 1)
      if (!item.pcm) { finishDirection(); break }
      waitingBytes -= item.pcm.byteLength
      emitPCM(item.pcm)
    }
    return true
  }
  const stop = (reason?: string) => {
    if (disposed) return
    disposed = true
    cancelPlayback()
    controller.abort()
    clearTimeout(timer)
    if (capture) { capture.port.onmessage = null; capture.disconnect() }
    if (player) { player.port.onmessage = null; player.onprocessorerror = null; player.disconnect() }
    sourceNode?.disconnect()
    silent?.disconnect()
    stream?.getTracks().forEach(track => track.stop())
    if (socket && socket.readyState < WebSocket.CLOSING) socket.close(reason ? 4000 : 1000, reason && /^[a-z_]{1,48}$/.test(reason) ? reason : reason ? 'client_error' : 'user_stop')
    void audio?.close().catch(() => {})
  }
  const fail = (code?: string) => { if (!disposed) { stop(code ?? 'client_error'); options.onError(code) } }
  timer = setTimeout(() => fail(), 35000)
  // Enter the audio context while the click still has transient user activation (iOS PWA).
  void (async () => {
    try {
      // Explicit user action has already occurred; ask for mic permission before
      // requesting a short-lived ticket. Do not send audio until server ready.
      if (disposed) return
      audio = new AudioContext({ latencyHint: 'interactive' })
      await audio.resume()
      if (disposed) return
      const acquired = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true }, video: false })
      if (disposed) { acquired.getTracks().forEach(track => track.stop()); return }
      stream = acquired
      await audio.audioWorklet.addModule('/call-audio-processor.js')
      if (disposed) return
      if (options.audio) {
        await audio.audioWorklet.addModule('/ambient-interpretation-playback.js')
        if (disposed) return
        player = new AudioWorkletNode(audio, 'ambient-interpretation-playback', { numberOfInputs: 0, numberOfOutputs: 1, outputChannelCount: [1] })
        player.port.onmessage = ({ data }: MessageEvent<{ type: string; sequence?: number }>) => {
          if (disposed) return
          if (data.type === 'overflow') { cancelPlayback(); return }
          if (data.type === 'idle' && data.sequence === sequence) {
            clearTimeout(playbackWatchdog)
            playbackDeadline = 0
            if (advancePlayback()) return
            playbackActive = false
            playbackUntil = acousticTail()
          }
        }
        player.onprocessorerror = () => {
          audioFailed = true
          cancelPlayback()
          options.onAudioUnavailable?.()
        }
        player.connect(audio.destination)
      }
      const response = await options.request('/api/calls/interpretation/session', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ source: options.source, target: options.target, consent: true, ...(options.speakerAware ? { speakerAware: true } : {}) }), signal: controller.signal,
      })
      if (!response.ok) { fail(response.status === 404 ? 'backend_missing' : response.status === 503 ? 'provider_unavailable' : undefined); return }
      const data = await response.json() as { ticket?: string; speakerAware?: boolean }
      if (disposed) return
      if (!data.ticket) throw new Error('No ticket')
      if (options.speakerAware && data.speakerAware !== true) { fail('backend_missing'); return }
      const endpoint = new URL('/api/calls/interpretation/stream', API || location.origin)
      endpoint.protocol = endpoint.protocol === 'https:' ? 'wss:' : 'ws:'
      socket = new WebSocket(endpoint)
      socket.onopen = () => {
        if (disposed || socket?.readyState !== WebSocket.OPEN) return
        if (options.audio && typeof SpeechSynthesisUtterance !== 'undefined') {
          const voices = window.speechSynthesis?.getVoices?.() ?? []
          for (const code of [options.source, options.target]) {
            const locale = interpretationLanguages[code]?.[0] ?? code
            const match = voices.find(v => v.localService && v.lang.replace('_', '-').toLowerCase() === locale.toLowerCase())
            if (match) localVoices.set(code, match)
          }
        }
        socket.send(JSON.stringify({ ticket: data.ticket, ...(options.audio ? { audio: true, strictDirection: true, detectLanguage: true } : {}), ...(localVoices.size === 2 ? { deviceSpeech: true } : {}) }))
      }
      socket.onerror = () => fail('network_disconnected')
      socket.onclose = () => fail('network_disconnected')
      let ready = false
      const aliases: Record<string, string> = { 'zh-hans': 'zh', 'pt-br': 'pt', fil: 'tl', nb: 'no' }
      const normalize = (code: string) => aliases[code.toLowerCase()] ?? code.toLowerCase()
      socket.onmessage = event => {
        if (disposed) return
        try {
          const message = JSON.parse(event.data) as { type: string; code?: string; phase?: CalibrationPhase; source?: string; target?: string; speaker?: SpeakerSide; text?: string; finished?: boolean; audio?: boolean; synthesized?: boolean; voice?: string; data?: string }
          if (message.type === 'error') { fail(message.code); return }
          if (message.type === 'ready' && !ready) {
            synthesized = options.audio === true && message.synthesized === true
            ready = true
            clearTimeout(timer)
            sourceNode = audio!.createMediaStreamSource(stream!)
            capture = new AudioWorkletNode(audio!, 'chatnet-media-translation', { processorOptions: { frameSamples: options.speakerAware ? 1600 : 640 } })
            silent = audio!.createGain()
            silent.gain.value = 0
            const canInterrupt = acquired.getAudioTracks()[0]?.getSettings?.().echoCancellation === true
            const onset: ArrayBuffer[] = []
            capture.port.onmessage = ({ data }: MessageEvent<ArrayBuffer>) => {
              if (socket?.readyState === WebSocket.OPEN) {
                if (socket.bufferedAmount > 64000) {
                  onset.length = 0
                  congestedSince ??= performance.now()
                  // Never accumulate stale microphone frames. A transient stall
                  // is not a fatal error; reconnect only on persistent congestion.
                  if (performance.now() - congestedSince > 8000) fail('network_disconnected')
                  return
                }
                congestedSince = undefined
                const pcm = new DataView(data)
                let energy = 0
                const samples = Math.floor(pcm.byteLength / 2)
                for (let i = 0; i < samples; i++) { const sample = pcm.getInt16(i * 2, true) / 32768; energy += sample * sample }
                const level = samples ? Math.sqrt(energy / samples) : 0
                const gated = playbackActive || Boolean(audio && audio.currentTime < playbackUntil)
                // ponytail: sustained post-AEC energy, not speaker identification. Reject short clinks.
                if (gated && canInterrupt && level >= 0.04) {
                  if (onset.length < 2) { onset.push(data); socket.send(new ArrayBuffer(data.byteLength)); return }
                  if (playbackActive) cancelPlayback(true)
                  playbackUntil = 0
                } else if (gated) {
                  onset.length = 0
                  socket.send(new ArrayBuffer(data.byteLength))
                  return
                }
                setSpeaking(false)
                recentPeak = Math.max(level, recentPeak * 0.98)
                const threshold = Math.max(0.012, Math.min(0.025, recentPeak / 6))
                speechQuietMs = level >= threshold ? 0 : Math.min(pauseMs, speechQuietMs + samples / 16)
                if (!gated && level < 0.04) onset.length = 0
                for (const frame of onset) socket.send(frame)
                onset.length = 0
                socket.send(data)
                if (!reading && speechQuietMs >= pauseMs && deferred.length) flushDeferred()
                if (pending.length) readMissing()
              }
            }
            sourceNode.connect(capture)
            capture.connect(silent)
            silent.connect(audio!.destination)
            options.onReady()
            if (options.audio && message.audio !== true) options.onAudioUnavailable?.()
            return
          }
          if (!ready) return
          if (options.speakerAware && message.type === 'calibration') {
            if (message.phase && ['self','other','checking','ready','uncertain'].includes(message.phase)) options.onCalibration?.(message.phase)
            return
          }
          if (!['original','translated','boundary','utterance','audio','read'].includes(message.type)) return
          const source = normalize(message.source ?? '')
          const target = normalize(message.target ?? '')
          if (!((source === options.source && target === options.target) || (source === options.target && target === options.source))) return
          if (message.type === 'read') {
            if (synthesized && enabled && typeof message.text === 'string' && message.text.trim() && message.text.length <= 4000) {
              if (pending.length >= 16) { fail('provider_unavailable'); return }
              pending.push({direction: target, text: message.text, voice: message.voice})
            }
            return
          }
          if (message.type === 'audio') {
            if (options.audio && !options.speakerAware && typeof message.data === 'string') play(target, message.data)
            return
          }
          if (message.type === 'boundary' && options.audio && !options.speakerAware) {
            if (interrupted === target) interrupted = undefined
            if (deferred.some(item => item.direction === target)) {
              if (deferred.filter(item => item.direction === target).at(-1)?.pcm) deferred.push({ direction: target })
            } else boundary(target)
            if (synthesized) return // Text is already complete; this boundary belongs to earlier audio.
          }
          if (message.type === 'utterance') {
            if (options.speakerAware && typeof message.text === 'string' && message.text.trim() && message.text.length <= 2000 && message.speaker && ['self','other','unknown'].includes(message.speaker)) options.onUtterance?.({ type:'utterance', source, target, text: message.text, speaker: message.speaker })
            return
          }
          if (!options.speakerAware && (message.type === 'boundary' || (typeof message.text === 'string' && message.text.length <= 4000))) options.onFragment({ type: message.type as LiveFragment['type'], text: message.text, finished: message.finished === true, source, target })
        } catch { fail() }
      }
      stream.getAudioTracks().forEach(track => track.addEventListener('ended', () => fail('microphone_ended'), { once: true }))
    } catch (error) {
      // Defer synchronous setup failures until the caller has installed its session handle.
      const name = (error as { name?: string } | null)?.name
      queueMicrotask(() => fail(['NotAllowedError', 'NotFoundError', 'NotReadableError', 'SecurityError'].includes(name ?? '') ? 'microphone_permission' : undefined))
    }
  })()
  return { stop: () => stop(), setAudioEnabled(value) { if (disposed) return; enabled = options.audio === true && value; if (!enabled) cancelPlayback() } }
}