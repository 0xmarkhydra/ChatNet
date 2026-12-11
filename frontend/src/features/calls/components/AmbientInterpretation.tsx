import { useEffect, useRef, useState } from 'react'
import { ArrowLeftRight, AudioLines, Captions, Check, ChevronDown, Copy, Download, Headphones, History, Languages, Maximize, MessagesSquare, Mic, RotateCw, Save, Search, ShieldCheck, Square, Trash2, Volume2, X } from 'lucide-react'
import { createPortal } from 'react-dom'
import { useUiLocale, useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogTrigger, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import type { CallRequest } from '../lib/calls'
import { translateAmbient } from '../api/ambientTranslation'
import { interpretationLanguages, interpretationOptions, interpretationPair, languageBase, canDistinguishSpeakers } from '../lib/interpretationLanguages'
import { applyLiveFragment, canUseAmbientLive, startAmbientLive, type SpeakerSide, type CalibrationPhase } from '../api/ambientLive'
import { LiveTranslationPreview, type Preview } from '../api/liveTranslationPreview'

type RecognitionResult = { isFinal: boolean; 0: { transcript: string } }
type RecognitionEvent = { resultIndex: number; results: ArrayLike<RecognitionResult> }
type Recognition = {
  lang: string
  continuous: boolean
  interimResults: boolean
  onresult: ((event: RecognitionEvent) => void) | null
  onerror: ((event: { error: string }) => void) | null
  onend: (() => void) | null
  start(): void
  abort(): void
}
type RecognitionConstructor = new () => Recognition
const nativeName = (code: string) => interpretationLanguages[code]?.[1] ?? code
const shortCode = (code: string) => code === 'zh-hant' ? 'ZH-T' : code === 'pt-pt' ? 'PT-PT' : code === 'tl' ? 'FIL' : code.toUpperCase()
const foldLanguage = (text: string) => text.toLocaleLowerCase().normalize('NFD').replace(/\p{M}/gu, '').replace(/đ/g,'d')
type Segment = { id: number; original: string; source: string; target: string; side: SpeakerSide; attribution?: 'voice' | 'language'; translation?: string; failed?: boolean }
type Mode = 'auto' | 'listen' | 'conversation'
type View = 'normal' | 'caption' | 'face'
type SavedSession = { id: string; time: number; segments: Segment[] }
const localeFor = (code: string) => interpretationLanguages[code]?.[0] ?? code
const transcript = (items: Segment[]) => items.filter(item => item.translation).map(item => `${item.original}\n${item.translation}`).join('\n\n')
function loadHistory(key: string): SavedSession[] {
  try {
    const data: unknown = JSON.parse(localStorage.getItem(key) ?? '[]')
    if (!Array.isArray(data)) return []
    return data.filter((item): item is SavedSession => item && typeof item.id === 'string' && typeof item.time === 'number' && Array.isArray(item.segments) && item.segments.every((s: Segment) => s && typeof s.original === 'string' && typeof s.translation === 'string' && typeof s.source === 'string' && typeof s.target === 'string' && typeof s.id === 'number' && ['self','other','unknown'].includes(s.side))).slice(0, 10)
  } catch { return [] }
}
type Session = { recognition: Recognition; timer?: number }

function recognitionConstructor() {
  if (typeof window === 'undefined') return undefined
  const browser = window as Window & { SpeechRecognition?: RecognitionConstructor; webkitSpeechRecognition?: RecognitionConstructor }
  return browser.SpeechRecognition ?? browser.webkitSpeechRecognition
}

function closeSession(session: Session | null) {
  if (!session) return
  window.clearTimeout(session.timer)
  session.recognition.onresult = null
  session.recognition.onerror = null
  session.recognition.onend = null
  try { session.recognition.abort() } catch { /* Already ended. */ }
}

export default function AmbientInterpretation({ request, initialTarget = 'vi', accountId }: { request: CallRequest; initialTarget?: string; accountId?: number }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const normalized = initialTarget.toLowerCase() === 'fil' ? 'tl' : initialTarget.toLowerCase() === 'zh-hant' ? 'zh-hant' : initialTarget.toLowerCase() === 'pt-pt' ? 'pt-pt' : initialTarget.split('-')[0].toLowerCase()
  const [target, setTarget] = useState(interpretationOptions('auto','target').includes(normalized) ? normalized : 'vi')
  const [source, setSource] = useState(normalized === 'en' ? 'vi' : 'en')
  const [listening, setListening] = useState(false)
  const [error, setError] = useState<UiCopyKey | null>(null)
  const [segments, setSegmentState] = useState<Segment[]>([])
  const segmentsRef = useRef<Segment[]>([])
  // All asynchronous producers share the latest transcript, not a render snapshot.
  function setSegments(update: Segment[] | ((items: Segment[]) => Segment[])) {
    const next = typeof update === 'function' ? update(segmentsRef.current) : update
    segmentsRef.current = next
    setSegmentState(next)
  }
  const [mode, setMode] = useState<Mode>('auto')
  const [settingsExpanded, setSettingsExpanded] = useState(true)
  const [view, setView] = useState<View>('normal')
  const [side, setSide] = useState<'self' | 'other'>('other')
  const [partial, setPartial] = useState('')
  const [preview, setPreview] = useState<Preview | null>(null)
  const [connecting, setConnecting] = useState(false)
  const [preferVoice, setPreferVoice] = useState(true)
  const [calibration, setCalibration] = useState<CalibrationPhase | null>(null)
  const voiceSupported = canDistinguishSpeakers(source,target)
  const voiceMode = mode === 'auto' && preferVoice && voiceSupported
  const live = useRef<{ stop: () => void } | null>(null)
  const liveOpen = useRef(new Map<string, number>())
  const liveGeneration = useRef(0)
  const previews = useRef<LiveTranslationPreview | null>(null)
  const [elapsed, setElapsed] = useState(0)
  const [speaking, setSpeaking] = useState(false)
  const [notice, setNotice] = useState<UiCopyKey | null>(null)
  const [historyOpen, setHistoryOpen] = useState(false)
  const [languagePicker, setLanguagePicker] = useState<'source' | 'target' | null>(null)
  const [languageQuery, setLanguageQuery] = useState('')
  const historyKey = accountId === undefined ? '' : `chatnet.interpretation.history.${accountId}`
  const [history, setHistory] = useState<SavedSession[]>(() => historyKey ? loadHistory(historyKey) : [])
  const logRef = useRef<HTMLDivElement>(null)
  const mobileScrollRef = useRef<HTMLDivElement>(null)
  const utteranceRef = useRef<SpeechSynthesisUtterance | null>(null)
  const session = useRef<Session | null>(null)
  const controllers = useRef(new Map<number, AbortController>())
  const nextId = useRef(0)
  const secureContext = typeof window !== 'undefined' && window.isSecureContext !== false
  const supported = secureContext && (mode === 'auto' ? canUseAmbientLive() : Boolean(recognitionConstructor()))
  const unsupportedMessage = !secureContext ? 'calls.ambientSecureContext' : mode === 'auto' ? 'calls.ambientLiveUnsupported' : 'calls.ambientUnsupported'
  const names = new Intl.DisplayNames([locale === 'auto' ? 'vi' : locale], { type: 'language' })

  useEffect(() => {
    if (!listening) return
    const started = Date.now()
    const timer = window.setInterval(() => setElapsed(Math.floor((Date.now() - started) / 1000)), 1000)
    return () => window.clearInterval(timer)
  }, [listening])
  useEffect(() => {
    const log = logRef.current
    if (!log || (!segments.length && !partial)) return
    const mobileScroll = mobileScrollRef.current
    if (mobileScroll && mobileScroll.clientHeight > 0 && mobileScroll.scrollHeight > mobileScroll.clientHeight) {
      mobileScroll.scrollTop = mobileScroll.scrollHeight
    } else {
      log.scrollTop = log.scrollHeight
    }
  }, [segments, partial, preview, view])
  useEffect(() => {
    if (view === 'normal') return
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') setView('normal') }
    document.body.classList.add('interpretation-fullscreen-active')
    document.addEventListener('keydown', onKey)
    return () => {
      document.body.classList.remove('interpretation-fullscreen-active')
      document.removeEventListener('keydown', onKey)
    }
  }, [view])
  useEffect(() => {
    const openSessions = liveOpen.current
    const inFlightTranslations = controllers.current
    const invalidateLive = () => { ++liveGeneration.current }
    const stopOnHide = () => {
      if (document.visibilityState !== 'hidden') return
      invalidateLive()
      live.current?.stop(); live.current = null; liveOpen.current.clear(); setConnecting(false); setCalibration(null)
      previews.current?.reset()
      closeSession(session.current)
      session.current = null
      setListening(false)
      setPartial('')
      if (utteranceRef.current) { utteranceRef.current = null; window.speechSynthesis?.cancel(); setSpeaking(false) }
      for (const controller of controllers.current.values()) controller.abort()
      controllers.current.clear()
      setSegments(items => items.map(item => item.translation || item.side === 'unknown' ? item : { ...item, failed: true }))
    }
    document.addEventListener('visibilitychange', stopOnHide)
    return () => {
      document.removeEventListener('visibilitychange', stopOnHide)
      invalidateLive()
      live.current?.stop(); live.current = null; openSessions.clear()
      previews.current?.reset(false)
      if (utteranceRef.current) { utteranceRef.current = null; window.speechSynthesis?.cancel() }
      closeSession(session.current)
      session.current = null
      for (const controller of inFlightTranslations.values()) controller.abort()
      inFlightTranslations.clear()
    }
  }, [])

  function stop() {
    ++liveGeneration.current
    live.current?.stop(); live.current = null; liveOpen.current.clear(); setConnecting(false); setCalibration(null)
    previews.current?.reset()
    closeSession(session.current)
    session.current = null
    setListening(false)
    setPartial('')
    // A disconnected streaming turn cannot finish; keep its text retryable.
    setSegments(items => items.map(item => item.original && !item.translation && item.side !== 'unknown' && !controllers.current.has(item.id) ? { ...item, failed: true } : item))
  }

  function translate(segment: Segment) {
    if (segment.side === 'unknown' || controllers.current.has(segment.id)) return
    const controller = new AbortController()
    controllers.current.set(segment.id, controller)
    const update = (changes: Partial<Segment>) => {
      if (controller.signal.aborted || controllers.current.get(segment.id) !== controller) return
      setSegments(items => items.map(item => item.id === segment.id ? { ...item, ...changes } : item))
    }
    const reuse = previews.current?.take(segment.original, segment.target)
    if (reuse) controller.signal.addEventListener('abort', reuse.abort, { once: true })
    const timeout = window.setTimeout(() => {
      update({ failed: true })
      controller.abort()
      controllers.current.delete(segment.id)
    }, 20000)
    void (reuse ? reuse.promise.catch(() => { if (controller.signal.aborted) throw new Error('Cancelled'); return translateAmbient(request, segment.original, segment.target, controller.signal) }) : translateAmbient(request, segment.original, segment.target, controller.signal))
      .then(translation => update({ translation, failed: false }))
      .catch(() => update({ failed: true }))
      .finally(() => {
        window.clearTimeout(timeout)
        if (controllers.current.get(segment.id) === controller) controllers.current.delete(segment.id)
      })
  }

  function start(direction: 'self' | 'other' = side) {
    if (!secureContext) return
    if (mode === 'auto') {
      if (live.current || !canUseAmbientLive() || speaking || languageBase(source) === languageBase(target) || document.visibilityState === 'hidden') return
      setError(null); setConnecting(true); setElapsed(0); setCalibration(voiceMode ? 'self' : null)
      liveOpen.current.clear()
      const generation = ++liveGeneration.current
      const isCurrent = () => liveGeneration.current === generation
      live.current = startAmbientLive({ request, source, target, speakerAware: voiceMode,
        onCalibration: phase => { if (isCurrent()) setCalibration(phase) },
        onUtterance: utterance => {
          if (!isCurrent()) return
          const segment: Segment = { id: ++nextId.current, original: utterance.text, source: utterance.source, target: utterance.target, side: utterance.speaker, attribution: 'voice' }
          if (segment.side !== 'unknown' && controllers.current.size >= 4) {
            setSegments(items => [...items.slice(-49), { ...segment, failed: true }]); stop(); setError('calls.ambientBusy'); return
          }
          setSegments(items => [...items.slice(-49), segment]); if (segment.side !== 'unknown') translate(segment)
        },
        onReady: () => { if (isCurrent()) { setConnecting(false); setListening(true) } },
        onError: code => { if (!isCurrent()) return; stop(); setError(code === 'microphone_permission' ? 'calls.ambientSpeechError' : (code === 'speaker_calibration' || code === 'speaker_sample_timeout') ? 'calls.ambientVoiceCalibrationError' : code === 'speaker_busy' ? 'calls.ambientBusy' : code === 'speaker_provider' || code === 'provider_unavailable' || code === 'backend_missing' ? 'calls.ambientVoiceProviderError' : 'calls.ambientAutoError') },
        onFragment: fragment => {
          if (!isCurrent()) return
          setSegments(items => applyLiveFragment(items, fragment, liveOpen.current, () => ++nextId.current, target))
        },
      })
      return
    }
    const Constructor = recognitionConstructor()
    if (!Constructor || session.current || speaking || document.visibilityState === 'hidden' || languageBase(source) === languageBase(target)) return
    setSide(direction)
    setElapsed(0)
    setPartial('')
    const from = mode === 'conversation' && direction === 'self' ? target : source
    const to = mode === 'conversation' && direction === 'self' ? source : target
    previews.current = new LiveTranslationPreview(request, setPreview, () => controllers.current.size < 3)
    const seen = new Set<number>()
    let restarts = 0
    setError(null)
    let recognition: Recognition
    try { recognition = new Constructor() } catch { setError('calls.ambientSpeechError'); return }
    const active: Session = { recognition }
    session.current = active
    recognition.lang = localeFor(from)
    recognition.continuous = mode === 'listen'
    recognition.interimResults = true
    recognition.onresult = event => {
      if (session.current !== active) return
      const pending: string[] = []
      restarts = 0
      for (let i = event.resultIndex; i < event.results.length; i++) {
        const result = event.results[i]
        if (!result) continue
        if (!result.isFinal) { pending.push(result[0].transcript); continue }
        if (seen.has(i)) continue
        seen.add(i)
        const original = result[0].transcript.trim().slice(0, 600)
        if (!original) continue
        const segment: Segment = { id: ++nextId.current, original, source: from, target: to, side: mode === 'conversation' ? direction : 'other' }
        if (controllers.current.size >= 4) {
          setSegments(items => [...items.slice(-49), { ...segment, failed: true }])
          setError('calls.ambientBusy')
          stop()
          break
        }
        setSegments(items => [...items.slice(-49), segment])
        translate(segment)
      }
      if (session.current === active) {
        const text = pending.join(' ').slice(0, 600)
        setPartial(text)
        if (text) previews.current?.offer(text, to)
        else previews.current?.reset()
      }
    }
    recognition.onerror = event => {
      if (session.current !== active || event.error === 'no-speech' || (mode === 'listen' && event.error === 'network' && restarts < 4)) return
      setError('calls.ambientSpeechError')
      stop()
    }
    recognition.onend = () => {
      if (session.current !== active) return
      setPartial('')
      previews.current?.reset()
      if (mode === 'conversation') { stop(); return }
      if (++restarts > 4) { setError('calls.ambientSpeechError'); stop(); return }
      seen.clear()
      active.timer = window.setTimeout(() => {
        if (session.current !== active) return
        if (document.visibilityState === 'hidden') { stop(); return }
        try { recognition.start() } catch { setError('calls.ambientSpeechError'); stop() }
      }, Math.min(500 * 2 ** (restarts - 1), 4000))
    }
    try { recognition.start(); setListening(true) }
    catch { setError('calls.ambientSpeechError'); stop() }
  }

  function assignSpeaker(item: Segment, who: 'self' | 'other') {
    if (item.side !== 'unknown' || controllers.current.size >= 4) return
    const assigned = { ...item, side: who, source: who === 'self' ? item.target : item.source, target: who === 'self' ? item.source : item.target }
    setSegments(items => items.map(entry => entry.id === item.id ? assigned : entry)); translate(assigned)
  }

  function clear() {
    liveOpen.current.clear(); previews.current?.reset()
    for (const controller of controllers.current.values()) controller.abort()
    controllers.current.clear()
    setSegments([])
    setPartial('')
    setError(null)
    setNotice(null)
  }

  function speak(item: Segment) {
    if (!item.translation || !('speechSynthesis' in window) || typeof SpeechSynthesisUtterance === 'undefined') return
    stop() // prevent the microphone from transcribing its own playback
    if (utteranceRef.current) { utteranceRef.current = null; window.speechSynthesis.cancel() }
    const utterance = new SpeechSynthesisUtterance(item.translation)
    utterance.lang = localeFor(item.target)
    utteranceRef.current = utterance
    setSpeaking(true)
    const done = () => {
      if (utteranceRef.current === utterance) { utteranceRef.current = null; setSpeaking(false) }
    }
    utterance.onend = done
    utterance.onerror = () => { done(); setNotice('calls.ambientActionError') }
    try { window.speechSynthesis.speak(utterance) } catch { done(); setNotice('calls.ambientActionError') }
  }

  async function copyText(value: string) {
    try { await navigator.clipboard.writeText(value); setNotice('calls.ambientCopied') }
    catch { setNotice('calls.ambientActionError') }
  }

  function download() {
    const url = URL.createObjectURL(new Blob([transcript(segments)], { type: 'text/plain;charset=utf-8' }))
    const a = document.createElement('a')
    a.href = url
    a.download = 'chatnet-interpretation.txt'
    document.body.append(a)
    try { a.click() } catch { setNotice('calls.ambientActionError') }
    finally { a.remove(); window.setTimeout(() => URL.revokeObjectURL(url), 30000) }
  }

  function persist(items: SavedSession[]) {
    if (!historyKey) return false
    try {
      localStorage.setItem(historyKey, JSON.stringify(items))
      setHistory(items)
      return true
    } catch { setNotice('calls.ambientActionError'); return false }
  }

  function save(now: number) {
    const completed = segments.filter(item => item.translation)
    if (!completed.length) return
    if (persist([{ id: String(now), time: now, segments: completed }, ...history].slice(0, 10))) setNotice('common.saved')
  }

  function restore(item: SavedSession) {
    stop()
    for (const controller of controllers.current.values()) controller.abort()
    controllers.current.clear()
    setSegments(item.segments.map(entry => ({ ...entry, id: ++nextId.current })))
    setHistoryOpen(false)
    setNotice(null)
  }

  const sameLanguage = languageBase(source) === languageBase(target)
  const ready = supported && !sameLanguage && !speaking
  const hasTranslation = segments.some(item => item.translation)
  const last = [...segments].reverse().find(item => item.translation)
  const latest = segments.at(-1)
  const selfLast = [...segments].reverse().find(item => item.translation && item.side === 'self')
  const otherLast = [...segments].reverse().find(item => item.translation && item.side === 'other')
  const unresolvedSpeaker = [...segments].reverse().find(item => item.side === 'unknown')
  const playbackAvailable = typeof window !== 'undefined' && 'speechSynthesis' in window
  const languageName = (code: string) => {
    const tag = code === 'zh' ? 'zh-Hans' : code === 'pt' ? 'pt-BR' : code === 'tl' ? 'fil' : code
    return names.of(tag) || interpretationLanguages[code]?.[2] || code
  }
  const changeMode = (next: Mode) => {
    const [from,to] = interpretationPair(next,source,target)
    setSource(from); setTarget(to); setMode(next); setNotice(null); setError(null)
  }
  const canSwap = interpretationOptions(mode,'source').includes(target) && interpretationOptions(mode,'target').includes(source)
  const pickerOptions = (which: 'source' | 'target', value: string) => interpretationOptions(mode,which).filter(code => foldLanguage([code, shortCode(code), ...interpretationLanguages[code], languageName(code)].join(' ')).includes(foldLanguage(languageQuery.trim()))).sort((a,b) => a === b ? 0 : a === value ? -1 : b === value ? 1 : languageName(a).localeCompare(languageName(b), locale === 'auto' ? 'vi' : locale))
  const duration = String(Math.floor(elapsed / 60)).padStart(2, '0') + ':' + String(elapsed % 60).padStart(2, '0')
  const idle = !listening && !speaking && !connecting
  const calibrationKey: UiCopyKey = calibration === 'self' ? 'calls.ambientVoiceSelf' : calibration === 'other' ? 'calls.ambientVoiceOther' : calibration === 'checking' ? 'calls.ambientVoiceChecking' : calibration === 'uncertain' ? 'calls.ambientVoiceUncertain' : 'calls.ambientVoiceReady'
  const status = !supported ? t(unsupportedMessage) : connecting ? t('calls.ambientConnecting') : listening ? t(voiceMode ? calibrationKey : mode === 'auto' ? 'calls.ambientAutoListening' : 'calls.listening') : speaking ? t('calls.speaking') : t('calls.ambientReady')
  const activity = <span className={'flex min-w-0 items-center gap-ui-2 text-center text-ui-label font-medium ' + (listening ? 'text-destructive' : 'text-muted-foreground')}>
    <span className={'relative flex size-2.5 shrink-0 rounded-full ' + (listening ? 'bg-destructive' : speaking ? 'bg-primary' : 'bg-muted-foreground/50')}>
      {listening && <span className="absolute inset-0 animate-ping rounded-full bg-destructive/50 motion-reduce:animate-none" />}
    </span>{status}{listening && <span className="tabular-nums">{duration}</span>}
  </span>
  const wave = <div aria-hidden="true" className="hidden h-7 items-center justify-center gap-1 @min-interpretation-wide:flex [@media(max-height:680px)]:hidden">
    {[8,14,22,12,26,18,9,24,15,28,12,19,8,14,22,10,17].map((height, i) =>
      <span key={i} className={'w-1 rounded-full transition-colors ' + (listening ? 'animate-pulse bg-primary motion-reduce:animate-none' : 'bg-muted-foreground/25')} style={{height, animationDelay: (i % 5) * 90 + 'ms'}} />)}
  </div>
  const displaySegment = (item: Segment) => <article key={item.id} className={'group flex w-full items-start gap-ui-2 ' + (item.side === 'self' ? 'flex-row-reverse' : '')}>
    <span className={'mt-1 grid size-8 shrink-0 place-items-center rounded-xl ' + (item.side === 'self' ? 'bg-primary text-primary-foreground' : 'bg-muted text-muted-foreground')}><Languages size={16} aria-hidden="true" /></span>
    <div className={'min-w-0 max-w-[90%] rounded-2xl border px-ui-3 py-ui-3 @min-interpretation-wide:max-w-[90%] @min-interpretation-wide:px-ui-4 ' + (item.side === 'self' ? 'rounded-tr-sm border-primary/15 bg-primary/8' : 'rounded-tl-sm border-border bg-card')}>
      <div className="mb-ui-2 flex flex-wrap items-center gap-ui-2 text-ui-label text-muted-foreground">
        {mode !== 'listen' && <span className="font-semibold">{t(item.side === 'unknown' ? 'calls.ambientVoiceUnknown' : item.attribution === 'language' ? 'calls.ambientVoiceByLanguage' : item.side === 'self' ? 'calls.ambientYou' : 'calls.ambientOther')}</span>}
        {item.side !== 'unknown' && <><span>{languageName(item.source)}</span><ArrowLeftRight size={12} aria-hidden="true"/><span>{languageName(item.target)}</span></>}
      </div>
      <p className="wrap-anywhere text-sm leading-relaxed text-muted-foreground">{item.original}</p>
      <div className={'mt-ui-2 wrap-anywhere text-xl leading-relaxed font-semibold @min-interpretation-wide:text-2xl ' + (item.failed ? 'text-destructive' : 'text-foreground')} lang={localeFor(item.target)}>{item.side === 'unknown' ? t('calls.ambientVoiceChoose') : item.translation ?? t(item.failed ? 'calls.ambientTranslateError' : 'calls.translating')}</div>
      {item.side === 'unknown' && <div className="mt-2 flex flex-wrap gap-2">{(['self','other'] as const).map(who => <Button key={who} variant="outline" size="sm" onClick={() => assignSpeaker(item,who)}>{t(who === 'self' ? 'calls.ambientYou' : 'calls.ambientOther')}</Button>)}</div>}
      {(item.translation || item.failed) && <div className="mt-ui-2 flex justify-end gap-ui-1">
        {item.translation && <>
          <Button variant="ghost" size="icon" className="size-8 rounded-full text-muted-foreground" aria-label={t('common.copy')} title={t('common.copy')} onClick={() => void copyText(item.translation!)}><Copy size={15}/></Button>
          <Button variant="ghost" size="icon" className="size-8 rounded-full text-muted-foreground" aria-label={t('calls.ambientRead')} title={t('calls.ambientRead')} disabled={!playbackAvailable || speaking} onClick={() => speak(item)}><Volume2 size={16}/></Button>
        </>}
        {item.failed && <Button variant="outline" size="sm" onClick={() => {
          if (controllers.current.size >= 4 || controllers.current.has(item.id)) return
          setSegments(items => items.map(entry => entry.id === item.id ? { ...entry, failed: false } : entry))
          translate(item)
        }}>{t('common.retry')}</Button>}
      </div>}
    </div>
  </article>
  const selectLanguage = (label: UiCopyKey, value: string, which: 'source' | 'target') => <Dialog open={languagePicker === which} onOpenChange={open => { setLanguagePicker(open ? which : null); setLanguageQuery('') }}>
    <DialogTrigger asChild>
      <Button variant="outline" disabled={!idle} className="h-auto min-h-17 w-full min-w-0 flex-col items-stretch justify-center gap-1 rounded-xl border-border bg-card px-2 py-2.5 text-left whitespace-normal hover:border-primary/45 @min-interpretation-wide:min-h-19 @min-interpretation-wide:px-ui-3" aria-label={t(label) + ': ' + languageName(value)}>
        <span className="wrap-anywhere text-xs font-medium text-muted-foreground">{t(label)}</span>
        <span className="flex min-w-0 items-center gap-1.5">
          <span className="grid size-6 shrink-0 place-items-center text-lg leading-none" aria-hidden="true">{interpretationLanguages[value]?.[4] ?? "🌐"}</span>
          <span className="min-w-0 flex-1 wrap-anywhere text-sm leading-tight font-semibold">{nativeName(value)}</span><ChevronDown size={15} className="shrink-0 text-muted-foreground"/>
        </span>
      </Button>
    </DialogTrigger>
    <DialogContent showCloseButton={false} className="flex h-[min(72dvh,560px)] max-h-[calc(100dvh-16px)] w-full max-w-lg flex-col gap-0 overflow-hidden rounded-t-3xl rounded-b-none p-0 max-sm:top-auto max-sm:bottom-0 max-sm:translate-y-0 sm:w-[calc(100%-2rem)] sm:rounded-2xl" onOpenAutoFocus={event => { event.preventDefault() }}>
      <div className="mx-auto mt-2 h-1 w-9 shrink-0 rounded-full bg-muted-foreground/30 sm:hidden"/>
      <div className="flex shrink-0 items-center justify-between gap-2 px-4 pt-3 pb-2">
        <div className="min-w-0"><DialogTitle>{t('common.language')}</DialogTitle><DialogDescription className="text-xs">{t(label)} · {interpretationOptions(mode,which).length}</DialogDescription></div>
        <Button variant="ghost" size="icon" aria-label={t('common.close')} onClick={() => setLanguagePicker(null)}><X size={20}/></Button>
      </div>
      <div className="relative mx-4 mb-2 flex h-11 shrink-0 items-center gap-2 rounded-xl border border-border bg-muted/40 px-3 focus-within:border-primary/50">
        <Search size={18} className="shrink-0 text-muted-foreground"/>
        <input value={languageQuery} onChange={event => setLanguageQuery(event.target.value)} placeholder={t('common.search')} aria-label={t('common.search')} className="min-w-0 flex-1 bg-transparent text-base outline-none"/>
        {languageQuery && <Button variant="ghost" size="icon" className="size-8" aria-label={t('common.clearSearch')} onClick={() => setLanguageQuery('')}><X size={16}/></Button>}
      </div>
      <div className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-3 pb-[max(12px,env(safe-area-inset-bottom))]">
        {pickerOptions(which, value).map(code => <Button key={code} variant="ghost" aria-pressed={value === code} className={"mb-1 h-14 w-full justify-start gap-3 rounded-xl px-3 text-left " + (value === code ? "bg-primary/10 text-primary" : "hover:bg-muted")} onClick={() => {
          if (!idle) return
          if (which === 'source') {
            if (languageBase(code) === languageBase(target)) setTarget(interpretationOptions(mode,'target').includes(source) && languageBase(source) !== languageBase(code) ? source : languageBase(code) === 'vi' ? 'en' : 'vi')
            setSource(code)
          } else {
            if (languageBase(code) === languageBase(source)) setSource(interpretationOptions(mode,'source').includes(target) && languageBase(target) !== languageBase(code) ? target : languageBase(code) === 'vi' ? 'en' : 'vi')
            setTarget(code)
          }
          setLanguagePicker(null)
        }}>
          <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-muted text-2xl leading-none" aria-hidden="true">{interpretationLanguages[code]?.[4] ?? "🌐"}</span>
          <span className="flex min-w-0 flex-1 flex-col gap-0.5"><span className="truncate text-sm font-semibold">{nativeName(code)}</span><span className="truncate text-xs font-normal text-muted-foreground">{languageName(code)} · {shortCode(code)}</span></span>
          {value === code && <Check size={19} className="text-primary" aria-hidden="true"/>}
        </Button>)}
        {!pickerOptions(which,value).length && <p className="py-10 text-center text-sm text-muted-foreground">{t('common.noResults')}</p>}
      </div>
    </DialogContent>
  </Dialog>
  const micClass = "h-auto min-h-12 w-full min-w-0 rounded-2xl px-ui-3 py-ui-2 text-center text-sm leading-tight font-semibold whitespace-normal @min-interpretation-wide:min-h-14"
  const microphone = <div className="flex min-w-0 flex-col items-center gap-ui-2">
    <div role="status" className="flex min-h-6 w-full items-center justify-center rounded-lg bg-muted/50 px-2 py-1">{activity}</div>
    {wave}
    {!supported && secureContext && mode === 'auto' && recognitionConstructor() && <Button variant="outline" size="sm" className="w-full" onClick={() => { changeMode('conversation'); setSettingsExpanded(true); setView('normal') }}>{t('calls.ambientManual')}</Button>}
    {speaking ? <Button size="lg" variant="outline" className={micClass} onClick={() => { utteranceRef.current = null; window.speechSynthesis.cancel(); setSpeaking(false) }}><Square size={18}/>{t('calls.ambientStopRead')}</Button> :
      connecting ? <Button variant="outline" size="lg" className={micClass} onClick={stop}><Square size={18}/>{t('common.cancel')}</Button> :
      listening ? <Button variant="destructive" size="lg" className={micClass} onClick={stop}><Square size={18}/>{t('calls.ambientStop')}</Button> :
      mode !== 'conversation' ? <Button size="lg" className={micClass + " shadow-sm"} disabled={!ready} onClick={() => { setSettingsExpanded(false); start('other') }}><Mic size={20}/>{t(mode === 'auto' ? 'calls.ambientAutoStart' : 'calls.ambientStart')}</Button> :
      <div className="grid w-full grid-cols-2 gap-2">
        <Button className={micClass + " gap-1.5"} disabled={!ready} onClick={() => { setSettingsExpanded(false); start('self') }}><Mic size={18}/><span className="truncate">{t('calls.ambientYou')}</span></Button>
        <Button variant="outline" className={micClass + " gap-1.5"} disabled={!ready} onClick={() => { setSettingsExpanded(false); start('other') }}><Mic size={18}/><span className="truncate">{t('calls.ambientOther')}</span></Button>
      </div>}
  </div>
  const toolbar = <div className="grid grid-cols-4 items-stretch gap-1.5 border-t border-border-subtle pt-ui-2">
    <Button variant="outline" className="h-auto min-h-11 min-w-0 flex-col justify-center gap-1 rounded-xl border-border/70 bg-muted/25 px-1 py-2 text-muted-foreground hover:border-primary/35 hover:bg-primary/5 hover:text-primary [@media(max-height:680px)]:h-11 [@media(max-height:680px)]:justify-center [@media(max-height:680px)]:py-1" title={t('calls.ambientFace')} aria-label={t('calls.ambientFace')} disabled={mode === 'listen'} onClick={() => setView('face')}>
      <RotateCw size={18} strokeWidth={1.8}/><span className="w-full wrap-anywhere text-center text-interpretation-action leading-tight font-medium whitespace-normal hidden @min-interpretation-wide:block [@media(max-height:680px)]:hidden">{t('calls.ambientFace')}</span>
    </Button>
    <Button variant="outline" className="h-auto min-h-11 min-w-0 flex-col justify-center gap-1 rounded-xl border-border/70 bg-muted/25 px-1 py-2 text-muted-foreground hover:border-primary/35 hover:bg-primary/5 hover:text-primary [@media(max-height:680px)]:h-11 [@media(max-height:680px)]:justify-center [@media(max-height:680px)]:py-1" title={t('calls.ambientRead')} aria-label={t('calls.ambientRead')} disabled={!last || speaking || !playbackAvailable} onClick={() => { if (last) speak(last) }}>
      <Volume2 size={18} strokeWidth={1.8}/><span className="w-full wrap-anywhere text-center text-interpretation-action leading-tight font-medium whitespace-normal hidden @min-interpretation-wide:block [@media(max-height:680px)]:hidden">{t('calls.ambientRead')}</span>
    </Button>
    <Button variant="outline" className="h-auto min-h-11 min-w-0 flex-col justify-center gap-1 rounded-xl border-border/70 bg-muted/25 px-1 py-2 text-muted-foreground hover:border-primary/35 hover:bg-primary/5 hover:text-primary [@media(max-height:680px)]:h-11 [@media(max-height:680px)]:justify-center [@media(max-height:680px)]:py-1" title={t('common.download')} aria-label={t('common.download')} disabled={!hasTranslation} onClick={download}>
      <Download size={18} strokeWidth={1.8}/><span className="w-full wrap-anywhere text-center text-interpretation-action leading-tight font-medium whitespace-normal hidden @min-interpretation-wide:block [@media(max-height:680px)]:hidden">{t('common.download')}</span>
    </Button>
    <Button variant="outline" className="h-auto min-h-11 min-w-0 flex-col justify-center gap-1 rounded-xl border-border/70 bg-muted/25 px-1 py-2 text-muted-foreground hover:border-primary/35 hover:bg-primary/5 hover:text-primary [@media(max-height:680px)]:h-11 [@media(max-height:680px)]:justify-center [@media(max-height:680px)]:py-1" title={t('common.save')} aria-label={t('common.save')} disabled={!hasTranslation || listening || connecting || accountId === undefined} onClick={() => save(Date.now())}>
      <Save size={18} strokeWidth={1.8}/><span className="w-full wrap-anywhere text-center text-interpretation-action leading-tight font-medium whitespace-normal hidden @min-interpretation-wide:block [@media(max-height:680px)]:hidden">{t('common.save')}</span>
    </Button>
  </div>

  const content = view === 'normal' ? <section className="@container mx-auto flex min-h-0 w-full min-w-0 max-w-360 flex-1 flex-col gap-ui-2 bg-background p-ui-2 text-foreground md:gap-ui-4 md:p-ui-4" aria-labelledby="ambient-interpretation-title">
    <header className="flex shrink-0 items-center justify-between gap-ui-2 rounded-2xl border border-border bg-card px-ui-3 py-ui-2 @min-interpretation-wide:px-ui-4 @min-interpretation-wide:py-ui-3">
      <div className="flex min-w-0 items-center gap-ui-3">
        <div className="grid size-11 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary @min-interpretation-wide:size-12"><AudioLines size={25}/></div>
        <div className="min-w-0">
          <h2 id="ambient-interpretation-title" className="text-base leading-tight font-bold @min-interpretation-wide:text-xl">{t('calls.ambientTitle')}</h2>
          <p className="hidden text-sm text-muted-foreground @min-interpretation-wide:block">{t('calls.ambientHint')}</p>
        </div>
      </div>
      <div className="flex shrink-0 items-center gap-2">
        {accountId !== undefined && <Button variant={historyOpen ? 'secondary' : 'outline'} size="icon" className="size-10 rounded-xl" onClick={() => setHistoryOpen(!historyOpen)} aria-label={t('calls.historyShort')} title={t('calls.historyShort')} aria-expanded={historyOpen}><History size={18}/></Button>}
        <Button variant="outline" size="icon" className="size-10 rounded-xl" onClick={() => setView('caption')} aria-label={t('calls.ambientFullscreen')} title={t('calls.ambientFullscreen')}><Maximize size={18}/></Button>
      </div>
    </header>
    <div className="relative flex min-h-0 min-w-0 flex-1 flex-col gap-ui-2 @min-interpretation-wide:grid @min-interpretation-wide:grid-cols-[minmax(220px,260px)_minmax(0,1fr)] @min-interpretation-wide:grid-rows-[minmax(0,1fr)_auto] @min-interpretation-wide:gap-ui-4">
      <div ref={mobileScrollRef} data-testid="interpretation-scroll" className="flex min-h-0 min-w-0 flex-1 flex-col gap-ui-2 overflow-y-auto overscroll-contain @min-interpretation-wide:contents">
      <aside className="flex shrink-0 min-w-0 flex-col gap-ui-1 rounded-xl border border-border bg-card p-ui-2 @min-interpretation-wide:min-h-0 @min-interpretation-wide:col-start-1 @min-interpretation-wide:row-start-1 @min-interpretation-wide:overflow-y-auto @min-interpretation-wide:overscroll-contain @min-interpretation-wide:p-ui-3">
        <Button variant="ghost" size="sm" className="h-9 w-full justify-between @min-interpretation-wide:hidden" aria-expanded={settingsExpanded} aria-controls="interpretation-settings" onClick={() => setSettingsExpanded(value => !value)}><span className="min-w-0 truncate">{t("common.settings")} · {shortCode(source)} ↔ {shortCode(target)}</span><ChevronDown size={16} className={settingsExpanded ? "rotate-180" : ""}/></Button>
        <div id="interpretation-settings" className={(settingsExpanded ? "flex" : "hidden") + " min-w-0 flex-col gap-ui-2 @min-interpretation-wide:flex [&>*]:shrink-0"}>
        <div className="grid grid-cols-3 items-stretch gap-1 rounded-2xl border border-border/60 bg-muted/60 p-1 @min-interpretation-wide:grid-cols-1">
          {(['auto', 'conversation', 'listen'] as const).map(value => <Button key={value} variant={mode === value ? 'default' : 'ghost'} className={"h-auto min-h-12 min-w-0 flex-col justify-center gap-1 rounded-xl px-1 py-2 text-xs font-semibold whitespace-normal @min-interpretation-wide:min-h-11 @min-interpretation-wide:flex-row @min-interpretation-wide:justify-start @min-interpretation-wide:gap-2.5 @min-interpretation-wide:px-3 " + (mode === value ? "shadow-sm" : "text-muted-foreground hover:text-foreground")} aria-pressed={mode === value} disabled={!idle} onClick={() => changeMode(value)}>
            {value === 'auto' ? <AudioLines size={17}/> : value === 'conversation' ? <MessagesSquare size={17}/> : <Headphones size={17}/>}
            <span className="min-w-0 text-center leading-tight @min-interpretation-wide:flex-1 @min-interpretation-wide:text-left">{t(value === 'auto' ? 'calls.ambientAuto' : value === 'conversation' ? 'calls.ambientManual' : 'calls.ambientListen')}</span>{mode === value && <Check size={15} className="hidden @min-interpretation-wide:block" aria-hidden="true"/>}
          </Button>)}
        </div>
        <p className="hidden text-sm leading-relaxed text-muted-foreground @min-interpretation-wide:block [@media(max-height:900px)]:hidden">{t(mode === 'auto' ? 'calls.ambientAutoHint' : mode === 'conversation' ? 'calls.ambientConversationHint' : 'calls.ambientListenHint')}</p>
        <div className="grid min-w-0 grid-cols-[minmax(0,1fr)_40px_minmax(0,1fr)] items-center gap-1 rounded-2xl bg-muted/50 p-1.5 @min-interpretation-wide:grid-cols-1 @min-interpretation-wide:gap-2 @min-interpretation-wide:p-ui-2">
          {selectLanguage(mode !== 'listen' ? 'calls.ambientOther' : 'calls.spokenLanguage', source, 'source')}
          <Button variant="outline" size="icon" className="size-10 justify-self-center rounded-full bg-card text-primary @min-interpretation-wide:rotate-90" aria-label={t('calls.ambientSwap')} title={t('calls.ambientSwap')} disabled={!idle || !canSwap} onClick={() => { setSource(target); setTarget(source) }}><ArrowLeftRight size={16}/></Button>
          {selectLanguage(mode !== 'listen' ? 'calls.ambientYou' : 'calls.targetLanguage', target, 'target')}
        </div>
        {mode === 'auto' && <><label className="flex items-center gap-2 rounded-xl border border-border px-3 py-2 text-sm font-medium"><input type="checkbox" checked={voiceMode} disabled={!idle || !voiceSupported} onChange={event => setPreferVoice(event.target.checked)}/><span className="min-w-0 flex-1">{t('calls.ambientVoiceToggle')}</span></label><p className="text-xs leading-relaxed text-muted-foreground">{t(voiceMode ? 'calls.ambientVoiceConsent' : 'calls.ambientAutoConsent')}{!voiceSupported && <> {t('calls.ambientVoiceUnsupported')}</>}</p></>}
        {sameLanguage && <p role="status" className="text-ui-label text-destructive">{t('calls.ambientSameLanguage')}</p>}
        <details className="rounded-xl text-ui-label text-muted-foreground @min-interpretation-wide:mt-auto @min-interpretation-wide:border @min-interpretation-wide:border-border @min-interpretation-wide:bg-muted/50 @min-interpretation-wide:p-ui-3">
          <summary className="cursor-pointer font-medium"><ShieldCheck size={14} className="mr-1 inline-block align-text-bottom text-primary"/>{t('calls.dataTransparency')}</summary>
          <p className="mt-ui-2 leading-relaxed">{t(voiceMode ? 'calls.ambientVoicePrivacy' : mode === 'auto' ? 'calls.ambientAutoPrivacy' : 'calls.ambientPrivacy')}</p>
        </details>
        </div>
      </aside>
      <div className="flex min-h-70 min-w-0 flex-[1_0_auto] flex-col overflow-hidden rounded-xl border border-border bg-card @min-interpretation-wide:min-h-0 @min-interpretation-wide:col-start-2 @min-interpretation-wide:row-span-2 @min-interpretation-wide:row-start-1">
        <div className="flex shrink-0 flex-wrap items-center justify-between gap-ui-2 border-b border-border px-ui-3 py-ui-2 @min-interpretation-wide:px-ui-4 @min-interpretation-wide:py-ui-3">
          <div className="flex min-w-0 items-center gap-ui-2"><Captions size={18} className="shrink-0 text-primary"/><h3 className="wrap-anywhere text-sm font-semibold">{t('calls.ambientTranscript')}</h3>{segments.length > 0 && <span className="rounded-full bg-muted px-2 py-0.5 text-xs tabular-nums text-muted-foreground">{segments.length}</span>}</div>
          <Button variant="ghost" size="sm" className="h-9 shrink-0 gap-1.5 rounded-lg px-2.5 text-xs text-muted-foreground hover:bg-destructive/10 hover:text-destructive" disabled={!segments.length && !partial} onClick={clear}><Trash2 size={15}/>{t('calls.ambientClear')}</Button>
        </div>
        <div ref={logRef} className="flex min-h-37.5 flex-1 flex-col gap-ui-3 bg-muted/25 p-ui-3 @min-interpretation-wide:min-h-0 @min-interpretation-wide:overflow-y-auto @min-interpretation-wide:overscroll-contain @min-interpretation-wide:gap-ui-4 @min-interpretation-wide:p-ui-5" role="log" aria-live="polite">
          {!segments.length && !partial && <div className="flex flex-1 flex-col items-center justify-center gap-ui-3 px-2 py-ui-3 text-center">
            <div className="relative grid size-16 place-items-center rounded-full border border-primary/15 bg-primary/5 @min-interpretation-wide:size-20">
              <div className="grid size-11 place-items-center rounded-full bg-primary/10 text-primary @min-interpretation-wide:size-20"><Languages size={32} strokeWidth={1.65}/></div>
              <span className="absolute -right-1 bottom-0 grid size-8 place-items-center rounded-full border-2 border-card bg-primary text-primary-foreground"><Mic size={16}/></span>
            </div>
            <h3 className="text-base font-semibold @min-interpretation-wide:text-lg">{status}</h3>
            <p className="max-w-xs text-sm leading-relaxed text-muted-foreground">{t('calls.ambientEmpty')}</p>
          </div>}
          {segments.map(displaySegment)}
          {partial && <div className="rounded-xl border border-dashed border-primary/40 bg-primary/5 p-ui-3" aria-live="off"><span className="mb-1 flex items-center gap-2 text-xs font-medium text-primary"><AudioLines size={15}/>{t('calls.listening')}</span><p className="wrap-anywhere text-sm text-foreground">{partial}</p>{preview && <p className="mt-2 wrap-anywhere text-xl font-semibold">{preview.translation}<span className="ml-2 text-xs font-normal text-muted-foreground">{t('calls.ambientPreview')}</span></p>}</div>}
        </div>
        {(error || notice) && <div className="shrink-0 border-t border-border px-ui-3 py-ui-2 text-ui-label">
          {error && <p role="alert" className="text-destructive">{t(error)}</p>}
          {notice && <p role="status">{t(notice)}</p>}
        </div>}
      </div>
      </div>
      <div role="group" aria-label={t("calls.ambientTitle")} data-testid="interpretation-controls" className="flex shrink-0 flex-col gap-ui-2 rounded-2xl border border-border bg-card px-ui-2 py-ui-2 shadow-ui-sm @min-interpretation-wide:col-start-1 @min-interpretation-wide:row-start-2 @min-interpretation-wide:gap-ui-3 @min-interpretation-wide:p-ui-4">
        {microphone}{toolbar}
      </div>
      {historyOpen && <div className="absolute inset-0 z-20 flex items-start justify-end bg-background/70 p-ui-2" onClick={() => setHistoryOpen(false)}>
        <section className="flex max-h-full w-full max-w-sm flex-col gap-ui-3 rounded-2xl border border-border bg-card p-ui-4 shadow-lg" onClick={event => event.stopPropagation()} aria-label={t('calls.historyShort')}>
          <div className="flex items-center justify-between"><h3 className="flex items-center gap-2 font-semibold"><History size={18}/>{t('calls.historyShort')}</h3><Button variant="ghost" size="icon" aria-label={t('common.close')} onClick={() => setHistoryOpen(false)}><X size={18}/></Button></div>
          <p className="text-sm text-muted-foreground">{t('calls.ambientLocalHistory')}</p>
          <div className="min-h-0 flex-1 overflow-y-auto">
            {!history.length && <p className="rounded-xl bg-muted p-ui-4 text-center text-sm text-muted-foreground">{t('calls.ambientNoHistory')}</p>}
            {history.map(item => <div key={item.id} className="mb-ui-1 flex items-center justify-between gap-2 rounded-xl border border-border p-ui-2">
              <Button variant="ghost" size="sm" className="min-w-0 flex-1 justify-start overflow-hidden" disabled={!idle} onClick={() => restore(item)}>{new Date(item.time).toLocaleString(locale === 'auto' ? undefined : locale)} · {item.segments.length}</Button>
              <Button variant="ghost" size="icon" aria-label={t('common.clear')} onClick={() => persist(history.filter(entry => entry.id !== item.id))}><Trash2 size={16}/></Button>
            </div>)}
          </div>
        </section>
      </div>}
    </div>
  </section> : <section className="interpretation-fullscreen fixed inset-0 z-(--soco-z-interpretation-fullscreen) flex min-h-0 flex-col gap-ui-3 overflow-y-auto bg-background p-ui-4 text-foreground" aria-labelledby="ambient-interpretation-title">
    <header className="flex shrink-0 items-center justify-between gap-ui-3"><h2 id="ambient-interpretation-title" className="flex items-center gap-2 font-semibold"><Captions size={20}/>{t(view === 'face' ? 'calls.ambientFace' : 'calls.ambientFullscreen')}</h2><Button variant="outline" size="icon" aria-label={t('common.close')} onClick={() => setView('normal')}><X size={20}/></Button></header>
    {view === 'face' ? <div className="flex min-h-0 flex-1 flex-col gap-ui-3 text-center">
      <div className="flex min-h-0 flex-1 rotate-180 flex-col justify-center gap-ui-2 overflow-auto rounded-3xl border border-border bg-muted p-ui-4"><small className="text-muted-foreground">{languageName(source)}</small><p className="wrap-anywhere text-2xl font-semibold sm:text-4xl">{selfLast?.translation ?? t('calls.ambientEmpty')}</p></div>
      <div className="flex min-h-0 flex-1 flex-col justify-center gap-ui-2 overflow-auto rounded-3xl bg-primary/10 p-ui-4"><small className="text-primary">{languageName(target)}</small><p className="wrap-anywhere text-2xl font-semibold sm:text-4xl">{otherLast?.translation ?? t('calls.ambientEmpty')}</p></div>
    </div> : <div className="flex min-h-0 flex-1 flex-col items-center justify-center gap-ui-4 overflow-y-auto rounded-3xl bg-muted/50 p-ui-4 text-center" role="log" aria-live="polite">
      <p className="max-w-4xl wrap-anywhere text-lg leading-relaxed text-muted-foreground">{partial || latest?.original}</p><p className="max-w-4xl wrap-anywhere text-3xl leading-tight font-bold sm:text-5xl">{partial ? preview?.translation ?? t('calls.translating') : latest ? latest.side === 'unknown' ? t('calls.ambientVoiceChoose') : latest.translation ?? t(latest.failed ? 'calls.ambientTranslateError' : 'calls.translating') : t('calls.ambientEmpty')}</p>
    </div>}
    {error && <p role="alert" className="text-destructive">{t(error)}</p>}
    {latest?.failed && !partial && view === 'caption' && <Button variant="outline" className="mx-auto shrink-0" onClick={() => { if (controllers.current.size >= 4 || controllers.current.has(latest.id)) return; setSegments(items => items.map(item => item.id === latest.id ? { ...item, failed: false } : item)); translate(latest) }}>{t('common.retry')}</Button>}
    {unresolvedSpeaker && <div className="mx-auto w-full max-w-sm shrink-0 space-y-2 rounded-xl border border-border bg-card p-3"><p className="line-clamp-2 wrap-anywhere text-sm text-muted-foreground">{unresolvedSpeaker.original}</p><p className="text-sm font-medium">{t('calls.ambientVoiceChoose')}</p><div className="grid grid-cols-2 gap-2">{(['self','other'] as const).map(who => <Button key={who} variant="outline" onClick={() => assignSpeaker(unresolvedSpeaker,who)}>{t(who === 'self' ? 'calls.ambientYou' : 'calls.ambientOther')}</Button>)}</div></div>}
    <div role="group" aria-label={t("calls.ambientTitle")} className="mx-auto w-full max-w-sm shrink-0">{microphone}</div>
  </section>
  return view === 'normal' ? content : createPortal(content, document.body)
}