import { useUiTranslation } from '@/shared/i18n/locale'
import { useRef, useState } from 'react'
import { Play, Pause, Volume2, VolumeX } from 'lucide-react'
import { cn } from '../lib/utils'

type MediaVideoProps = {
  src: string
  name: string
  deferVideo?: boolean
  className?: string
  onOpen?: () => void
  autoPlay?: boolean
  customControls?: boolean
  onError?: () => void
}

function durationLabel(seconds: number) {
  const total = Math.floor(seconds)
  const hours = Math.floor(total / 3600)
  const minutes = Math.floor(total / 60) % 60
  const rest = String(total % 60).padStart(2, '0')
  return hours ? `${hours}:${String(minutes).padStart(2, '0')}:${rest}` : `${minutes}:${rest}`
}

export default function MediaVideo({ src, name, deferVideo = false, className, onOpen, autoPlay, customControls = false, onError }: MediaVideoProps) {
  const trUi = useUiTranslation()
  const ref = useRef<HTMLVideoElement>(null)
  const [duration, setDuration] = useState<number | null>(null)
  const [current, setCurrent] = useState(0)
  const [playing, setPlaying] = useState(false)
  const [muted, setMuted] = useState(false)
  const [volume, setVolume] = useState(1)
  const [failed, setFailed] = useState(false)
  const [ready, setReady] = useState(false)
  const label = trUi('common.ui.videoNamed', { name })
  const native = !onOpen && !customControls
  const buttonClass = 'grid size-11 shrink-0 place-items-center rounded-full border-0 bg-transparent p-0 text-white hover:bg-white/15'

  function togglePlayback() {
    const video = ref.current
    if (!video) return
    if (video.paused) void video.play().catch(() => setPlaying(false))
    else video.pause()
  }

  const video = (
    <video
      ref={ref}
      className={cn('block max-w-full object-contain', className)}
      src={src}
      controls={native}
      muted={onOpen ? true : undefined}
      autoPlay={autoPlay}
      playsInline
      preload={deferVideo && native ? 'none' : 'metadata'}
      aria-label={label}
      onLoadStart={() => { setDuration(null); setCurrent(0); setFailed(false); setReady(false); setPlaying(false) }}
      onLoadedData={() => setReady(true)}
      onDurationChange={event => {
        const value = event.currentTarget.duration
        setDuration(Number.isFinite(value) && value > 0 ? value : null)
      }}
      onTimeUpdate={event => setCurrent(event.currentTarget.currentTime)}
      onPlay={() => setPlaying(true)}
      onPause={() => setPlaying(false)}
      onEnded={() => setPlaying(false)}
      onVolumeChange={event => {
        setMuted(event.currentTarget.muted)
        setVolume(event.currentTarget.volume)
      }}
      onError={() => { setFailed(true); setPlaying(false); onError?.() }}
    />
  )
  if (native) return video
  if (onOpen) return (
    <button type="button" aria-label={label}
      className="relative block max-w-full overflow-hidden rounded-xl border-0 bg-black p-0 text-white"
      onClick={event => { event.stopPropagation(); onOpen() }}>
      {video}
      <span className="pointer-events-none absolute inset-0 grid place-items-center">
        {failed ? <span className="rounded-md bg-black/70 p-2 text-xs">{trUi('common.ui.mediaFailed')}</span>
          : <span className="grid size-12 place-items-center rounded-full bg-black/50"><Play size={24} fill="currentColor" aria-hidden="true" /></span>}
      </span>
      {duration !== null && <span className="pointer-events-none absolute bottom-2 right-2 rounded bg-black/65 px-2 py-1 text-xs tabular-nums">{durationLabel(duration)}</span>}
    </button>
  )
  return (
    <div data-slot="custom-video-player" className="relative flex max-h-full max-w-full flex-col items-center justify-center overflow-hidden bg-black text-white">
      <div className="relative min-h-0 max-w-full overflow-hidden">
        {video}
        {(!ready || failed) && <div className="pointer-events-none absolute inset-0 grid place-items-center bg-black">
          {failed ? <span role="alert" className="p-3 text-sm">{trUi('common.ui.mediaFailed')}</span> : <span className="size-8 animate-spin rounded-full border-2 border-white/25 border-t-white motion-reduce:animate-none" />}
        </div>}
      </div>
      <div data-slot="video-controls" className="w-full shrink-0 bg-black/90 px-3 pb-2 pt-1" onClick={event => event.stopPropagation()}>
        <input type="range" min={0} max={duration ?? 1} step={0.1} value={Math.min(current, duration ?? 1)}
          disabled={duration === null} aria-label={label}
          className="block h-5 w-full cursor-pointer accent-white"
          onChange={event => { const value = Number(event.currentTarget.value); if (ref.current) ref.current.currentTime = value; setCurrent(value) }} />
        <div className="flex items-center gap-2">
          <button type="button" className={buttonClass} aria-label={playing ? trUi('common.ui.pause') : label} onClick={togglePlayback} disabled={failed}>
            {playing ? <Pause size={20} aria-hidden="true" /> : <Play size={20} aria-hidden="true" />}
          </button>
          <span className="text-xs tabular-nums">{durationLabel(current)} / {duration === null ? '—:—' : durationLabel(duration)}</span>
          <button type="button" className={cn(buttonClass, 'ml-auto')} aria-label={trUi(muted || volume === 0 ? 'common.ui.soundOn' : 'common.ui.soundOff')}
            onClick={() => {
              const video = ref.current
              if (!video) return
              if (video.volume === 0) { video.volume = 1; video.muted = false }
              else video.muted = !video.muted
            }}>
            {muted || volume === 0 ? <VolumeX size={20} aria-hidden="true" /> : <Volume2 size={20} aria-hidden="true" />}
          </button>
          <input type="range" min={0} max={1} step={0.01} value={muted ? 0 : volume}
            aria-label={trUi('common.ui.videoVolume')}
            aria-valuetext={`${Math.round((muted ? 0 : volume) * 100)}%`}
            className="h-5 w-20 min-w-0 cursor-pointer accent-white touch-none"
            onChange={event => {
              const video = ref.current
              if (!video) return
              video.volume = Number(event.currentTarget.value)
              video.muted = false
              setVolume(video.volume)
              setMuted(video.muted)
            }} />
        </div>
      </div>
    </div>
  )
}