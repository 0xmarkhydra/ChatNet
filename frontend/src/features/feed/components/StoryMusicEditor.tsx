import { useUiTranslation } from '@/shared/i18n/locale'
import { useCallback, useEffect, useRef, useState } from 'react'
import { ArrowLeft, Check, ChevronRight, Music2, Pause, Play, Search, Upload, X } from 'lucide-react'
import { jamendoMusicProvider, type MusicTrack } from '../api/musicProvider'
import { STORY_MUSIC_MAX_SECONDS, storyMusicSegment } from '../lib/storyTimeline'

export type StoryMusicSelection = { file?: File; trackId?: string; streamUrl?: string; provider?: 'jamendo'; start: number; duration: number; title?: string; artist?: string; devOnly?: boolean; license?: string; sourceUrl?: string }
type Props = { videoDuration?: number; saved: StoryMusicSelection | null; disabled: boolean; active?: boolean; onChange: (selection: StoryMusicSelection | null) => void; onPendingChange?: (pending: boolean) => void; onDone?: () => void }
const time = (seconds: number) => Math.floor(seconds / 60) + ':' + String(Math.floor(seconds % 60)).padStart(2, '0')
const round = 'grid size-10 shrink-0 place-items-center rounded-full border-0 bg-muted text-foreground disabled:opacity-40'
const primary = 'min-h-11 w-full rounded-full border-0 bg-primary px-4 font-semibold text-primary-foreground disabled:opacity-50'

export default function StoryMusicEditor({ videoDuration, saved, disabled, active = true, onChange, onPendingChange, onDone }: Props) {
  const trUi = useUiTranslation()
  const input = useRef<HTMLInputElement>(null)
  const audio = useRef<HTMLAudioElement>(null)
  const searchRef = useRef<AbortController | null>(null)
  const downloadRef = useRef<AbortController | null>(null)
  const [query, setQuery] = useState('')
  const [tracks, setTracks] = useState<MusicTrack[]>([])
  const [loading, setLoading] = useState(false)
  const [error, setError] = useState('')
  const [track, setTrack] = useState<MusicTrack | null>(null)
  const [local, setLocal] = useState<File | null>(null)
  const [localUrl, setLocalUrl] = useState('')
  const [screen, setScreen] = useState<'list' | 'trim'>('list')
  const [preview, setPreview] = useState<MusicTrack | null>(null)
  const [playing, setPlaying] = useState(false)
  const [length, setLength] = useState(0)
  const [start, setStart] = useState(0)
  const [duration, setDuration] = useState(15)
  const [saving, setSaving] = useState(false)
  const [wave, setWave] = useState<number[]>([])
  const videoMode = videoDuration !== undefined
  const requestedDuration = videoMode ? Math.min(videoDuration, STORY_MUSIC_MAX_SECONDS) : duration
  const { duration: segment, start: offset } = storyMusicSegment(length, requestedDuration, start, videoDuration)
  const minimum = videoMode ? 1 : 5
  const src = screen === 'trim' ? localUrl || track?.url : preview?.url

  const search = useCallback(async (term: string) => {
    searchRef.current?.abort()
    const request = new AbortController()
    searchRef.current = request
    setLoading(true); setError('')
    try {
      const data = await jamendoMusicProvider.search(term, request.signal)
      if (!request.signal.aborted) setTracks(data)
    } catch (e) {
      if (!request.signal.aborted) setError(e instanceof Error ? e.message : 'Không tìm được nhạc.')
    } finally { if (!request.signal.aborted) setLoading(false) }
  }, [])
  useEffect(() => {
    const player = audio.current
    if (!active) { player?.pause(); return }
    let current = true
    queueMicrotask(() => { if (current) void search('') })
    return () => { current = false; searchRef.current?.abort(); player?.pause() }
  }, [active, search])
  useEffect(() => () => downloadRef.current?.abort(), [])
  useEffect(() => {
    if (!local) return
    const url = URL.createObjectURL(local)
    let active = true
    queueMicrotask(() => { if (active) setLocalUrl(url) })
    return () => { active = false; URL.revokeObjectURL(url) }
  }, [local])
  useEffect(() => {
    if (!local) return
    let cancelled = false
    const context = new AudioContext()
    void local.arrayBuffer().then(bytes => context.decodeAudioData(bytes)).then(buffer => {
      if (cancelled) return
      const data = buffer.getChannelData(0)
      const size = Math.max(1, Math.floor(data.length / 100))
      const peaks = Array.from({ length: 100 }, (_, i) => {
        let peak = 0
        for (let j = i * size; j < Math.min(data.length, (i + 1) * size); j += 4) peak = Math.max(peak, Math.abs(data[j]))
        return peak
      })
      setWave(peaks)
    }).catch(() => {}).finally(() => { void context.close().catch(() => {}) })
    return () => { cancelled = true; void context.close().catch(() => {}) }
  }, [local])
  useEffect(() => { onPendingChange?.(saving) }, [saving, onPendingChange])

  function select(item: MusicTrack) {
    audio.current?.pause(); setPreview(null); setLocal(null); setLocalUrl(''); setTrack(item); setLength(item.duration || 0)
    setStart(0); setDuration(15); setWave(item.waveform ?? []); setError(''); setScreen('trim')
  }
  function pick(file: File) {
    if (!file.size || file.size > 20 * 1024 * 1024 || !/\.(mp3|wav|m4a|aac|ogg|flac|webm)$/i.test(file.name)) { setError('Tệp nhạc không hợp lệ hoặc lớn hơn 20 MB.'); return }
    audio.current?.pause(); setTrack(null); setPreview(null); setLocalUrl(''); setLocal(file); setLength(0); setStart(0); setDuration(15); setWave([]); setError(''); setScreen('trim')
  }
  function back() {
    audio.current?.pause(); setScreen('list'); setTrack(null); setLocal(null); setLocalUrl(''); setError('')
  }
  function toggle() {
    const player = audio.current
    if (!player || !src) return
    if (!player.paused) { player.pause(); return }
    if (screen === 'trim' && player.readyState >= 1) player.currentTime = offset
    void player.play().catch(() => setError('Không phát được nhạc.'))
  }
  async function save() {
    if (disabled || saving || segment < minimum || (!local && !track?.url)) return
    audio.current?.pause()
    setSaving(true); setError('')
    const request = new AbortController()
    downloadRef.current = request
    try {
      const file = local ?? undefined
      if (request.signal.aborted) return
      const selection = { file, start: offset, duration: segment, title: track?.title ?? file?.name, artist: track?.artist, trackId: track?.id, streamUrl: track?.url, provider: track ? 'jamendo' as const : undefined, devOnly: track?.devOnly, license: track?.license, sourceUrl: track?.sourceUrl }
      onChange(selection); back(); onDone?.()
    } catch (e) {
      if (!request.signal.aborted) setError(e instanceof Error ? e.message : 'Không tải được nhạc.')
    } finally { if (!request.signal.aborted) setSaving(false) }
  }
  return <div className="flex min-h-0 flex-col gap-3">
    <input ref={input} hidden type="file" accept=".mp3,.wav,.m4a,.aac,.ogg,.flac,.webm" onChange={event => { const file = event.currentTarget.files?.[0]; event.currentTarget.value = ''; if (file) pick(file) }} />
    <audio ref={audio} src={src} autoPlay={active && screen === 'list' && Boolean(preview)} preload={active && screen === 'trim' ? 'auto' : 'metadata'} onPlay={() => setPlaying(true)} onPause={() => setPlaying(false)} onEnded={() => setPlaying(false)} onLoadedMetadata={event => {
      if (screen === 'trim' && Number.isFinite(event.currentTarget.duration)) setLength(event.currentTarget.duration)
    }} onTimeUpdate={event => {
      if (screen === 'trim' && segment > 0 && event.currentTarget.currentTime >= offset + segment) event.currentTarget.currentTime = offset
    }} onError={() => { if (src) setError('Không phát được bài hát.') }} />
    {screen === 'list' ? <>
      <h2 className="m-0 text-center text-lg font-semibold">{trUi('feed.storyEditor.music')}</h2>
      {saved && <div className="flex items-center gap-2 rounded-xl bg-muted p-2 text-sm"><Check size={18}/><span className="min-w-0 flex-1 truncate">{saved.title ?? saved.file?.name} · {saved.duration}s</span><button type="button" className={round} aria-label={trUi('feed.storyEditor.removeMusic')} onClick={() => onChange(null)}><X size={18}/></button></div>}
      <form className="flex items-center gap-2 rounded-xl bg-muted px-3" onSubmit={event => { event.preventDefault(); void search(query) }}>
        <Search size={20}/><input value={query} onChange={event => setQuery(event.target.value)} placeholder={trUi('feed.storyEditor.searchMusicPlaceholder')} className="min-h-11 min-w-0 flex-1 border-0 bg-transparent text-sm outline-none" aria-label={trUi('feed.storyEditor.searchMusic')}/><button type="submit" className={round} aria-label={trUi('feed.storyEditor.search')}><ChevronRight size={19}/></button>
      </form>
      <div className="flex items-center justify-between text-sm font-semibold"><span>{query.trim() ? trUi('feed.storyEditor.searchResults') : trUi('feed.storyEditor.trending')}</span><span className="text-xs font-normal text-muted-foreground">Jamendo</span></div>
      <div className="max-h-[45dvh] min-h-24 overflow-y-auto">
        {loading && <p role="status" className="p-3 text-sm text-muted-foreground">{trUi('feed.storyEditor.searchingMusic')}</p>}
        {!loading && !tracks.length && !error && <p className="p-3 text-sm text-muted-foreground">{trUi('feed.storyEditor.noMusic')}</p>}
        {tracks.map(item => <div key={item.id} className="flex items-center gap-2 border-b border-border/50 py-2">
          <button type="button" className="flex min-w-0 flex-1 items-center gap-3 border-0 bg-transparent p-0 text-left text-foreground" onClick={() => select(item)}>
            <span className="grid size-12 shrink-0 place-items-center overflow-hidden rounded-lg bg-muted">{item.artwork ? <img src={item.artwork} alt="" loading="lazy" className="size-full object-cover"/> : <Music2 size={20}/>}</span>
            <span className="min-w-0 flex-1"><span className="block truncate text-sm font-semibold">{item.title}</span><span className="block truncate text-xs text-muted-foreground">{item.artist}{item.duration ? ' · ' + time(item.duration) : ''}</span></span>
          </button>
          <button type="button" className={round} aria-label={trUi('feed.storyEditor.previewMusic')} onClick={() => { if (preview?.id === item.id) { toggle(); return } audio.current?.pause(); setPreview(item); }}><span className="sr-only">{item.title}</span>{preview?.id === item.id && playing ? <Pause size={18}/> : <Play size={18}/>}</button>
          <button type="button" className={round} aria-label={trUi('feed.storyEditor.selectSegment')} onClick={() => select(item)}><ChevronRight size={18}/></button>
        </div>)}
      </div>
      {preview && <button type="button" className="flex items-center gap-2 rounded-lg border-0 bg-muted p-2 text-sm" onClick={toggle}>{playing ? <Pause size={16}/> : <Play size={16}/>}<span className="truncate">{preview.title}</span></button>}
      <button type="button" className="flex min-h-11 items-center justify-center gap-2 rounded-full border border-border bg-background text-sm font-semibold" onClick={() => input.current?.click()}><Upload size={18}/>{trUi('feed.storyEditor.uploadMusic')}</button>
    </> : <>
      <div className="flex items-center justify-between"><button type="button" className={round} aria-label={trUi('feed.storyEditor.back')} disabled={saving} onClick={back}><ArrowLeft size={20}/></button><h2 className="m-0 text-base font-semibold">{trUi('feed.storyEditor.editMusic')}</h2><span className="size-10"/></div>
      <div className="flex flex-col items-center gap-2 py-2">
        <span className="grid size-24 place-items-center overflow-hidden rounded-xl bg-muted">{track?.artwork ? <img src={track.artwork} className="size-full object-cover" alt=""/> : <Music2 size={32}/>}</span>
        <strong className="max-w-full truncate text-sm">{track?.title ?? local?.name}</strong><span className="text-xs text-muted-foreground">{track?.artist}</span>
        <button type="button" className={round} aria-label={playing ? trUi('feed.storyEditor.stop') : trUi('feed.storyEditor.previewSegment')} onClick={toggle}>{playing ? <Pause size={20}/> : <Play size={20}/>}</button>
      </div>
      <div className="flex items-center justify-between text-sm"><span>{trUi('feed.storyEditor.musicSegment')}</span><strong>{time(offset)} – {time(offset + segment)}</strong></div>
      <div className="relative overflow-hidden rounded-xl bg-muted">
        <svg viewBox="0 0 300 68" className="block h-16 w-full" aria-hidden="true">
          {wave.length ? wave.slice(0,100).map((value,i,arr) => { const height = Math.max(2, Math.min(1,value) * 58); return <rect key={i} x={i*300/arr.length} y={(68-height)/2} width={Math.max(1,300/arr.length-1)} height={height} rx="1" fill="currentColor" opacity=".5"/> }) : <line x1="0" y1="34" x2="300" y2="34" stroke="currentColor" opacity=".3"/>}
          {length > 0 && <rect x={offset/length*300} y="2" width={segment/length*300} height="64" rx="4" fill="none" stroke="currentColor" strokeWidth="2"/>}
        </svg>
        <input type="range" aria-label={trUi('feed.storyEditor.startPosition')} min={0} max={Math.max(0,length-segment)} step={.1} value={offset} disabled={saving || length < minimum} className="absolute inset-0 size-full cursor-ew-resize opacity-0" onChange={event => { const value = Number(event.target.value); setStart(value); if (audio.current && audio.current.readyState >= 1) audio.current.currentTime = value }}/>
      </div>
      <div className="flex justify-between text-xs text-muted-foreground"><span>0:00</span><span>{time(length)}</span></div>
      <span className="text-sm font-semibold">{trUi('feed.storyEditor.storyDuration')}</span>
      {videoMode ? <div className="grid gap-2 rounded-lg bg-muted p-3 text-xs">
        <div className="flex justify-between"><span>{trUi('feed.storyEditor.playVideo')}</span><span>{time(videoDuration)}</span></div>
        <div className="h-2 rounded-full bg-foreground/30"/>
        <div className="flex justify-between"><span>{trUi('feed.storyEditor.musicSegment')}</span><span>{time(segment)}</span></div>
        <div className="h-2 overflow-hidden rounded-full bg-foreground/10"><div className="h-full rounded-full bg-primary" style={{ width: (videoDuration ? Math.min(100, segment / videoDuration * 100) : 0) + '%' }}/></div>
      </div> : <div className="grid grid-cols-3 gap-2">{[5,10,15].map(seconds => <button key={seconds} type="button" disabled={length < seconds || saving} aria-pressed={duration === seconds} className={'min-h-10 rounded-full border-0 text-sm font-medium disabled:opacity-40 '+(duration===seconds?'bg-primary text-primary-foreground':'bg-muted text-foreground')} onClick={() => { setDuration(seconds); setStart(Math.min(start,Math.max(0,length-seconds))) }} >{seconds}s</button>)}</div>}


      <button type="button" className={primary} disabled={disabled || saving || segment < minimum || (!local && !track?.url)} onClick={() => void save()}>{saving ? trUi('feed.storyEditor.saving') : trUi('feed.storyEditor.addMusic')}</button>
    </>}
    {error && <p role="alert" className="m-0 text-sm text-destructive">{error}</p>}
  </div>
}
