import { useCallback, useEffect, useRef, useState } from 'react'
import { ArrowLeftRight, Check, ChevronDown, Languages, Mic, Search, Square, Volume2, VolumeX, X } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle, DialogDescription } from '@/shared/ui/dialog'
import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import type { CallRequest } from '../lib/calls'
import { interpretationLanguages, interpretationPair, interpretationOptions, languageBase } from '../lib/interpretationLanguages'
import { applyLiveFragment, canUseAmbientLive, startAmbientLive, type LiveSegment } from '../api/ambientLive'
import '../styles/live-interpretation-modal.css'

type Props = { request: CallRequest; initialTarget?: string; onClose: () => void }

export default function LiveInterpretationModal({ request, initialTarget = 'vi', onClose }: Props) {
  const t = useUiTranslation()
  const normalized = initialTarget.toLowerCase()
  const [[source, target], setPair] = useState(() => interpretationPair('auto', normalized === 'en' ? 'vi' : 'en', normalized))
  const [phase, setPhase] = useState<'idle' | 'connecting' | 'live'>('idle')
  const [audioEnabled, setAudioEnabled] = useState(true)
  const [speaking, setSpeaking] = useState(false)
  const [audioUnavailable, setAudioUnavailable] = useState(false)
  const [error, setError] = useState<UiCopyKey | null>(null)
  const [segments, setSegmentState] = useState<LiveSegment[]>([])
  const segmentsRef = useRef<LiveSegment[]>([])
  function setSegments(items: LiveSegment[]) { segmentsRef.current = items; setSegmentState(items) }
  const session = useRef<ReturnType<typeof startAmbientLive> | null>(null)
  const generation = useRef(0)
  const retryTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const audioEnabledRef = useRef(true)
  const openTurns = useRef(new Map<string, number>())
  const nextId = useRef(0)
  const log = useRef<HTMLDivElement>(null)
  const secure = typeof window !== 'undefined' && window.isSecureContext !== false
  const supported = secure && canUseAmbientLive()
  const languages = interpretationOptions('auto', 'source')
  const active = phase !== 'idle'
  const [picker, setPicker] = useState<'source' | 'target' | null>(null)
  const [query, setQuery] = useState('')
  const normalize = (value: string) => value.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase().replace(/đ/g, 'd')
  const filtered = languages.filter(code => normalize([code, ...interpretationLanguages[code].slice(1,4)].join(' ')).includes(normalize(query.trim())))
  const openPicker = (which: 'source' | 'target') => { setQuery(''); setPicker(which) }
  const closeModal = () => { stop(); onClose() }

  useEffect(() => {
    if (!active || !navigator.wakeLock) return
    let closed = false
    let lock: WakeLockSentinel | undefined
    void navigator.wakeLock.request('screen').then(value => {
      if (closed) return value.release()
      lock = value
    }).catch(() => { /* Low power mode may deny screen wake locks. */ })
    return () => {
      closed = true
      void lock?.release().catch(() => {})
    }
  }, [active])

  const release = useCallback(() => {
    generation.current++
    clearTimeout(retryTimer.current)
    session.current?.stop()
    session.current = null
    openTurns.current.clear()
  }, [])

  const stop = useCallback(() => {
    release()
    setSpeaking(false)
    setPhase('idle')
  }, [release])

  useEffect(() => {
    const onHide = () => { if (document.visibilityState === 'hidden') stop() }
    document.addEventListener('visibilitychange', onHide)
    window.addEventListener('pagehide', stop)
    return () => {
      document.removeEventListener('visibilitychange', onHide)
      window.removeEventListener('pagehide', stop)
      release()
    }
  }, [release, stop])

  useEffect(() => {
    if (log.current) log.current.scrollTop = log.current.scrollHeight
  }, [segments])

  function start(retry = false) {
    if (session.current || !supported || document.visibilityState === 'hidden') return
    setError(null)
    setAudioUnavailable(false)
    setPhase('connecting')
    openTurns.current.clear()
    const id = ++generation.current
    const current = () => generation.current === id
    let connectedAt: number | undefined
    session.current = startAmbientLive({
      request, source, target, speakerAware: false, audio: true,
      onSpeaking: value => { if (current()) setSpeaking(value) },
      onAudioUnavailable: () => { if (current()) setAudioUnavailable(true) },
      onReady: () => { if (current()) { connectedAt = Date.now(); setPhase('live') } },
      onError: code => {
        if (!current()) return
        // Each healthy 30-minute session gets a fresh retry, not a reconnect loop.
        if (connectedAt !== undefined && (!retry || Date.now() - connectedAt >= 60_000) && (code === 'network_disconnected' || code === 'provider_disconnected') && document.visibilityState !== 'hidden' && navigator.onLine) {
          release()
          setSpeaking(false)
          setPhase('connecting')
          const reconnectGeneration = generation.current
          retryTimer.current = setTimeout(() => {
            if (generation.current === reconnectGeneration && document.visibilityState !== 'hidden') start(true)
          }, 1200)
          return
        }
        stop()
        setError(code === 'microphone_permission' ? 'calls.ambientSpeechError' : 'calls.ambientModalError')
      },
      onFragment: fragment => {
        if (!current()) return
        // Preserve every recognized fragment, irrespective of speaker. The provider
        // supplies the direction; never wait for calibration or manual turn selection.
        setSegments(applyLiveFragment(segmentsRef.current, fragment, openTurns.current, () => ++nextId.current, target))
      },
    })
    session.current.setAudioEnabled?.(audioEnabledRef.current)
  }

  function change(which: 'source' | 'target', value: string) {
    if (active) return
    const other = which === 'source' ? target : source
    if (value === (which === 'source' ? source : target)) return
    if (languageBase(value) === languageBase(other)) setPair(which === 'source' ? [value, source] : [target, value])
    else setPair(which === 'source' ? [value, target] : [source, value])
    setSegments([])
    setError(null)
  }

  const unsupported = !secure ? 'calls.ambientSecureContext' : 'calls.ambientModalUnsupported'
  const chooseButton = (which: 'source' | 'target', code: string, label: UiCopyKey) => <Button
    variant="outline" disabled={active} className="live-language-button h-auto min-h-control-touch w-full min-w-0 justify-start whitespace-normal"
    aria-label={t(label) + ': ' + interpretationLanguages[code][1]} data-testid={'live-language-' + which}
    aria-expanded={picker === which} onClick={() => openPicker(which)}>
    <span className="live-language-flag" aria-hidden="true">{interpretationLanguages[code][4]}</span>
    <span className="min-w-0 flex-1 text-left"><span className="block text-xs font-normal text-muted-foreground">{t(label)}</span><span className="block wrap-anywhere leading-tight">{interpretationLanguages[code][1]}</span></span>
    <ChevronDown size={16} className="text-muted-foreground"/>
  </Button>
  return <Dialog open onOpenChange={open => { if (!open) closeModal() }}>
    <DialogContent className="live-interpretation-modal flex flex-col box-border gap-0 inset-0 m-auto translate-x-0 translate-y-0 w-full h-dvh max-h-dvh max-w-none min-w-0 min-h-0 overflow-hidden p-0 bg-card text-foreground app-mobile:pt-[env(safe-area-inset-top)] app-mobile:pb-[env(safe-area-inset-bottom)] app-mobile:pl-[env(safe-area-inset-left)] app-mobile:pr-[env(safe-area-inset-right)] app-desktop:top-[max(12px,env(safe-area-inset-top))] app-desktop:right-[max(12px,env(safe-area-inset-right))] app-desktop:bottom-[max(12px,env(safe-area-inset-bottom))] app-desktop:left-[max(12px,env(safe-area-inset-left))] app-desktop:w-auto app-desktop:max-w-180 app-desktop:h-[min(720px,calc(100dvh-max(12px,env(safe-area-inset-top))-max(12px,env(safe-area-inset-bottom))))] app-desktop:max-h-[calc(100dvh-max(12px,env(safe-area-inset-top))-max(12px,env(safe-area-inset-bottom)))]" showCloseButton={false} onEscapeKeyDown={event => { if (picker) { event.preventDefault(); setPicker(null) } }}>
    <div className="live-interpretation-heading">
      <Languages size={23} aria-hidden="true" className="text-primary shrink-0"/>
      <DialogTitle>{t('calls.ambientTab')}</DialogTitle>
      <Button size="icon" variant="ghost" aria-label={t('common.close')} onClick={closeModal}><X size={22}/></Button>
    </div>
    <div className="live-interpretation-body">
      <div className="live-interpretation-languages">
        {chooseButton('source',source,'calls.ambientOther')}
        <Button size="icon" variant="outline" className="live-language-swap" aria-label={t('calls.ambientSwap')} disabled={active} onClick={() => { setPicker(null); setPair([target, source]); setSegments([]); setError(null) }}><ArrowLeftRight size={18}/></Button>
        {chooseButton('target',target,'calls.ambientYou')}
      </div>
      {picker ? <section className="live-language-picker" aria-label={t('common.language')}>
        <div className="flex shrink-0 items-center justify-between gap-2"><h2 className="font-semibold">{t('common.language')}</h2><Button variant="ghost" size="sm" onClick={() => setPicker(null)}>{t('common.cancel')}</Button></div>
        <label className="live-language-search"><Search size={18} className="text-muted-foreground shrink-0"/><input value={query} onChange={event => setQuery(event.target.value)} placeholder={t('common.search')} aria-label={t('common.search')}/></label>
        <div className="live-language-options">
          {filtered.map(code => <Button key={code} variant="ghost" className="h-auto min-h-control-touch w-full justify-start whitespace-normal px-3 py-2" aria-pressed={code === (picker === 'source' ? source : target)} onClick={() => { change(picker,code); setPicker(null) }}>
            <span className="live-language-flag" aria-hidden="true">{interpretationLanguages[code][4]}</span>
            <span className="min-w-0 flex-1 text-left"><span className="block wrap-anywhere">{interpretationLanguages[code][1]}</span><span className="block text-xs font-normal text-muted-foreground">{interpretationLanguages[code][2]}</span></span>
            {code === (picker === 'source' ? source : target) && <Check size={18} className="text-primary"/>}
          </Button>)}
          {!filtered.length && <p className="live-interpretation-empty">{t('common.noResults')}</p>}
        </div>
      </section> : <div ref={log} role="log" aria-live="polite" className="live-interpretation-log" data-testid="live-interpretation-log">
        {!segments.length && <div className="live-interpretation-empty"><Languages size={36} className="text-primary"/><p>{t('calls.ambientEmpty')}</p></div>}
        {segments.map(item => <article key={item.id} className="live-interpretation-segment" data-direction={item.side}>
          {item.original && <p className="live-interpretation-original">{item.original}</p>}
          {item.translation && <p className="live-interpretation-translation">{item.translation}</p>}
        </article>)}
      </div>}
      <div className="live-interpretation-controls" data-testid="interpretation-controls">
        <p role="status" className="live-interpretation-status">{t(!supported ? unsupported : phase === 'live' ? speaking ? 'calls.ambientPlaybackWait' : 'calls.ambientAutoListening' : phase === 'connecting' ? 'calls.ambientConnecting' : 'calls.ambientReady')}</p>
        {error && <p role="alert" className="text-destructive text-sm">{t(error)}</p>}
        {audioUnavailable && <p role="alert" className="text-xs text-muted-foreground text-center">{t('calls.ambientAudioUnavailable')}</p>}
        <div className="grid w-full min-w-0 grid-cols-[48px_minmax(0,1fr)] items-center gap-2">
        <Button variant="outline" size="icon" className="size-12 shrink-0" aria-label={t('calls.ambientAudio')} aria-pressed={audioEnabled} disabled={audioUnavailable} onClick={() => { const next = !audioEnabled; audioEnabledRef.current = next; setAudioEnabled(next); session.current?.setAudioEnabled?.(next) }}>
          {audioEnabled ? <Volume2 size={20}/> : <VolumeX size={20}/>}
        </Button>
        <Button size="lg" className="live-mic-button w-full min-w-0 shrink whitespace-normal px-3 text-center" variant={active ? 'destructive' : 'default'} disabled={(!supported && !active) || Boolean(picker)} onClick={active ? stop : () => start()}>
          {active ? <Square size={18}/> : <Mic size={20}/>}
          {t(phase === 'connecting' ? 'common.cancel' : active ? 'calls.ambientStop' : 'calls.ambientAutoStart')}
        </Button>
        </div>
        <DialogDescription className="live-interpretation-consent">{t('calls.ambientModalConsent')}</DialogDescription>
      </div>
    </div>
    </DialogContent>
  </Dialog>
}