import { useEffect, useRef, useState } from 'react'
import { Camera, Images, MapPin, SwitchCamera, Type, RotateCcw, Check } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'

type Props = {
  onSelect: (files: File[], capturedAt?: string) => void
  onWrite: () => void
}

export default function NewsfeedCamera({ onSelect, onWrite }: Props) {
  const t = useUiTranslation()
  const video = useRef<HTMLVideoElement>(null)
  const gallery = useRef<HTMLInputElement>(null)
  const streamRef = useRef<MediaStream | null>(null)
  const activeCapture = useRef(0)
  const captureInFlight = useRef(false)
  const [facing, setFacing] = useState<'user' | 'environment'>('user')
  const [attempt, setAttempt] = useState(0)
  const [ready, setReady] = useState(false)
  const [failed, setFailed] = useState(false)
  const [shot, setShot] = useState<{ file: File; url: string; capturedAt: string } | null>(null)

  useEffect(() => {
    if (shot) return
    let active = true
    let stream: MediaStream | undefined
    const target = video.current
    // Each acquisition owns only its own stream, even when playback rejects
    // or permission resolves after switching cameras or leaving the screen.
    const releaseStream = () => {
      const owned = stream
      stream = undefined
      if (!owned) return
      if (target?.srcObject === owned) target.srcObject = null
      if (streamRef.current === owned) streamRef.current = null
      owned.getTracks().forEach(track => track.stop())
    }
    const acquire = async () => {
      try {
        stream = await navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: { ideal: facing }, width: { ideal: 1080 }, height: { ideal: 1080 } } })
        if (!active || !target) { releaseStream(); return }
        streamRef.current = stream
        target.srcObject = stream
        await target.play()
        if (active) setReady(true)
      } catch {
        releaseStream()
        if (active) setFailed(true)
      }
    }
    void acquire()
    return () => {
      active = false
      captureInFlight.current = false
      releaseStream()
    }
  }, [facing, attempt, shot])

  useEffect(() => () => { if (shot) URL.revokeObjectURL(shot.url) }, [shot])

  function resetCamera() {
    activeCapture.current++
    captureInFlight.current = false
    setReady(false)
    setFailed(false)
  }
  function capture() {
    const target = video.current
    const stream = streamRef.current
    if (captureInFlight.current || !ready || !target?.videoWidth || !target.videoHeight || !stream) return
    const canvas = document.createElement('canvas')
    const edge = Math.min(target.videoWidth, target.videoHeight)
    canvas.width = canvas.height = Math.min(edge, 1080)
    const context = canvas.getContext('2d')
    if (!context) { setReady(false); setFailed(true); return }
    const capturedAt = new Date().toISOString()
    const generation = ++activeCapture.current
    captureInFlight.current = true
    const failCapture = () => {
      captureInFlight.current = false
      setReady(false)
      setFailed(true)
    }
    try {
      if (facing === 'user') { context.translate(canvas.width, 0); context.scale(-1, 1) }
      context.drawImage(target, (target.videoWidth - edge) / 2, (target.videoHeight - edge) / 2, edge, edge, 0, 0, canvas.width, canvas.height)
      canvas.toBlob(blob => {
        if (generation !== activeCapture.current || streamRef.current !== stream) return
        if (!blob) { failCapture(); return }
        const file = new File([blob], 'soco-moment.jpg', { type: 'image/jpeg' })
        setShot({ file, capturedAt, url: URL.createObjectURL(blob) })
      }, 'image/jpeg', 0.9)
    } catch {
      failCapture()
    }
  }

  return (
    <section data-slot="newsfeed-camera" className="mx-auto flex min-h-full w-full max-w-120 flex-1 flex-col gap-4 bg-card px-4 py-4 text-foreground">
      <div className="flex flex-wrap items-center justify-between gap-2 px-1">
        <span className="inline-flex items-center gap-2 text-sm font-semibold text-primary"><Camera size={18} aria-hidden="true" />{t('feed.cameraMoment')}</span>
        <button type="button" onClick={onWrite} className="inline-flex min-h-11 items-center gap-1.5 rounded-xl bg-secondary px-3 text-sm font-medium"><Type size={16} aria-hidden="true" />{t('feed.writePost')}</button>
      </div>
      <div className="relative mx-auto my-auto aspect-square w-full max-w-[min(100%,max(180px,calc(100dvh-260px-env(safe-area-inset-top)-env(safe-area-inset-bottom))))] shrink-0 overflow-hidden rounded-camera-preview bg-neutral-950">
        {shot ? <img src={shot.url} alt={t('feed.cameraMoment')} className="h-full w-full object-cover" /> : <>
          <video ref={video} muted autoPlay playsInline aria-label={t('feed.cameraMoment')} className={`h-full w-full object-cover ${facing === 'user' ? '-scale-x-100' : ''}`} />
          {!ready && <div className="absolute inset-0 flex flex-col items-center justify-center gap-3 p-6 text-center text-white/85">
            <Camera size={32} aria-hidden="true" />
            <p role="status" className="text-sm">{t(failed ? 'feed.cameraUnavailable' : 'feed.cameraStarting')}</p>
            {failed && <button type="button" onClick={() => { resetCamera(); setAttempt(value => value + 1) }} className="min-h-11 rounded-xl bg-white/15 px-4 text-sm font-medium">{t('common.retry')}</button>}
          </div>}
        </>}
      </div>
      <input ref={gallery} type="file" accept="image/*,video/*" multiple hidden aria-label={t('common.ui.choosePostMedia')} onChange={event => {
        const files = Array.from(event.currentTarget.files ?? [])
        event.currentTarget.value = ''
        if (files.length) onSelect(files)
      }} />
      <div className="flex shrink-0 items-center justify-between gap-3 px-4">
        <button type="button" aria-label={t(shot ? 'feed.cameraRetake' : 'common.ui.choosePostMedia')} onClick={() => {
          if (shot) { resetCamera(); setShot(null) }
          else gallery.current?.click()
        }} className="grid size-12 shrink-0 place-items-center rounded-2xl bg-secondary text-foreground">
          {shot ? <RotateCcw size={24} aria-hidden="true" /> : <Images size={24} aria-hidden="true" />}
        </button>
        <button type="button" aria-label={t(shot ? 'feed.cameraUsePhoto' : 'feed.cameraCapture')} disabled={!shot && (!ready || failed)} onClick={() => shot ? onSelect([shot.file], shot.capturedAt) : capture()} className="grid size-19 shrink-0 place-items-center rounded-full border-2 border-primary bg-card p-1.5 disabled:opacity-40">
          <span className="grid size-full place-items-center rounded-full bg-primary text-primary-foreground">{shot ? <Check size={32} aria-hidden="true" /> : <Camera size={28} aria-hidden="true" />}</span>
        </button>
        <button type="button" disabled={Boolean(shot)} aria-label={t('feed.cameraSwitch')} onClick={() => { resetCamera(); setFacing(value => value === 'user' ? 'environment' : 'user') }} className="grid size-12 shrink-0 place-items-center rounded-2xl bg-secondary text-foreground disabled:opacity-40"><SwitchCamera size={24} aria-hidden="true" /></button>
      </div>
      <div className="flex shrink-0 items-center justify-center gap-1.5 text-center text-xs text-muted-foreground"><MapPin size={14} aria-hidden="true" />{t('feed.cameraLocationRequired')}</div>
    </section>
  )
}
