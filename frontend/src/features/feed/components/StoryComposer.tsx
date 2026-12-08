import type { StoryEditorDraft, StoryMusic } from '../types'
import StoryDraftExit from './StoryDraftExit'
import { Button } from '@/shared/ui/button'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { ImagePlus, Send, LoaderCircle, AlignLeft, AlignCenter, AlignRight, Square, Music2, Type, X, Undo2, Redo2, RotateCw, Minus, Plus, Sticker, Pencil, WandSparkles, Trash2, Volume2, VolumeX, Play, Pause } from 'lucide-react'
import StoryMusicEditor, { type StoryMusicSelection } from './StoryMusicEditor'
import { clamp, decodeStoryImage, emptyComposition, exportStoryComposition, hitLayer, layerBounds, newTransform, paintStory, paintStoryLayers, storyFilters, storyColors, storyFonts, storyFont, storyTextBackground, defaultStoryTextFormat, type StoryTextFormat, type StoryComposition, type StoryLayer, type StoryFilter } from '../lib/storyEditorLayers'
import { renderMusicStory } from '../utils/renderMusicStory'
import { renderEditedStoryVideo } from '../utils/renderEditedStoryVideo'
import { useStoryEditorMusicPreview } from '../hooks/useStoryEditorMusicPreview'
import { videoDuration as readVideoDuration } from '../lib/storyTimeline'

const icon = 'grid size-11 shrink-0 place-items-center rounded-full border-0 bg-black/60 text-white disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-white'
const action = 'inline-flex min-h-11 items-center justify-center gap-2 rounded-full border-0 bg-white px-5 font-semibold text-black disabled:opacity-50'
type Props = { initialEditor?: StoryEditorDraft; confirmExit?: boolean; onCancelExit?: () => void; onDiscard?: () => void; onSaveDraft?: (draft: StoryEditorDraft) => Promise<void>; file: File; busy: boolean; onPublish: (file: File, music?: StoryMusic, editor?: StoryEditorDraft) => Promise<boolean>; onBack: () => void; onClose: () => void; fileError?: string; onChangeFile: (file: File) => void }
type Tool = 'text' | 'music' | 'sticker' | 'filter' | 'draw' | null
type Point = { x: number; y: number }
type Gesture = { before: StoryComposition; layer: StoryLayer | null; points: Map<number, Point>; initial: Point; moved?: boolean; distance?: number; angle?: number; baseline?: StoryLayer }

export default function StoryComposer({ file, busy, onPublish, onBack, onClose, fileError, initialEditor, confirmExit, onCancelExit, onDiscard, onSaveDraft }: Props) {
  const trUi = useUiTranslation()
  const dialog = useRef<HTMLDialogElement>(null)
  const canvas = useRef<HTMLCanvasElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const background = useRef<HTMLImageElement | null>(null)
  const images = useRef(new Map<File, HTMLImageElement>())
  const gesture = useRef<Gesture | null>(null)
  const controller = useRef<AbortController | null>(null)
  const lastTextTap = useRef<{ id: string; time: number; point: Point } | null>(null)
  const [editingTextId, setEditingTextId] = useState<string | null>(null)
  const [scene, setScene] = useState<StoryComposition>(() => initialEditor?.scene ?? emptyComposition)
  const [past, setPast] = useState<StoryComposition[]>([])
  const [future, setFuture] = useState<StoryComposition[]>([])
  const [selected, setSelected] = useState<string | null>(null)
  const [tool, setTool] = useState<Tool>(null)
  const [text, setText] = useState('')
  const [textFormat, setTextFormat] = useState<StoryTextFormat>(defaultStoryTextFormat)
  const [textTab, setTextTab] = useState<'font' | 'color' | 'align' | 'background'>('font')
  const textFont = storyFont(textFormat)
  const [color, setColor] = useState<string>(storyColors[0])
  const [music, setMusic] = useState<StoryMusicSelection | null>(initialEditor?.music ?? null)
  const [rendering, setRendering] = useState(false)
  const [videoUrl, setVideoUrl] = useState('')
  const videoRef = useRef<HTMLVideoElement>(null)
  const [videoMuted, setVideoMuted] = useState(initialEditor?.videoMuted ?? false)
  const [videoPlaying, setVideoPlaying] = useState(false)
  const [videoTime, setVideoTime] = useState(0)
  const [videoDuration, setVideoDuration] = useState(0)
  const musicAudio = useRef<HTMLAudioElement>(null)
  const previewMusic = useStoryEditorMusicPreview(music, tool === 'music' || rendering || Boolean(confirmExit), videoRef, videoPlaying, musicAudio)
  const [musicPending, setMusicPending] = useState(false)
  const [error, setError] = useState('')
  const [ready, setReady] = useState(false)
  const [imagePending, setImagePending] = useState(false)
  const isVideo = /\.(mp4|mov|m4v|webm)$/i.test(file.name)
  const locked = busy || rendering
  const active = scene.layers.find(layer => layer.id === selected)

  useEffect(() => {
    const element = dialog.current
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null
    element?.showModal()
    return () => { element?.close(); controller.current?.abort(); previous?.focus({ preventScroll: true }) }
  }, [])
  useEffect(() => {
    let cancelled = false
    if (isVideo) {
      const url = URL.createObjectURL(file)
      queueMicrotask(() => { if (!cancelled) setVideoUrl(url) })
      void Promise.all((initialEditor?.scene.layers ?? []).map(async layer => {
        if (layer.kind === 'image') images.current.set(layer.file, await decodeStoryImage(layer.file))
      })).then(() => { if (!cancelled) setReady(true) }).catch(() => { if (!cancelled) setError(trUi('feed.storyMediaFailed')) })
      return () => { cancelled = true; URL.revokeObjectURL(url) }
    }
    void Promise.all([decodeStoryImage(file), ...((initialEditor?.scene.layers ?? []).filter(layer => layer.kind === 'image').map(async layer => { if (layer.kind === 'image') images.current.set(layer.file, await decodeStoryImage(layer.file)) }))]).then(([image]) => {
      if (!cancelled) { background.current = image; setReady(true) }
    }).catch(() => { if (!cancelled) setError('Không đọc được ảnh.') })
    return () => { cancelled = true }
  }, [file, isVideo, initialEditor, trUi])
  useEffect(() => {
    const ctx = canvas.current?.getContext('2d')
    if (!ctx || !ready) return
    const visibleScene = tool === 'text' && editingTextId ? { ...scene, layers: scene.layers.filter(layer => layer.id !== editingTextId) } : scene
    if (isVideo) {
      ctx.clearRect(0, 0, 720, 1280)
      paintStoryLayers(ctx, visibleScene, images.current)
    } else if (background.current) paintStory(ctx, background.current, visibleScene, images.current)
    else return
    if (active && !rendering && tool !== 'draw' && tool !== 'text') {
      const { w, h } = layerBounds(ctx, active, images.current)
      ctx.save()
      ctx.translate(active.x, active.y)
      ctx.rotate(active.rotation * Math.PI / 180)
      ctx.scale(active.scale, active.scale)
      ctx.strokeStyle = '#fff'
      ctx.lineWidth = 2 / active.scale
      ctx.setLineDash([8, 6])
      ctx.strokeRect(-w / 2, -h / 2, w, h)
      ctx.restore()
    }
  }, [scene, active, ready, rendering, tool, editingTextId, isVideo])

  useEffect(() => {
    const video = videoRef.current
    if (isVideo && (rendering || tool === 'music' || confirmExit)) video?.pause()
  }, [isVideo, rendering, tool, confirmExit])

  function remember(before: StoryComposition) {
    setPast(history => [...history.slice(-29), before])
    setFuture([])
  }
  function commit(next: StoryComposition) { remember(scene); setScene(next) }
  function updateLayer(next: StoryLayer) {
    commit({ ...scene, layers: scene.layers.map(layer => layer.id === next.id ? next : layer) })
  }
  function addLayer(layer: StoryLayer) {
    commit({ ...scene, layers: [...scene.layers, layer] })
    setSelected(layer.id)
    setTool(null)
  }
  function editText(layer: Extract<StoryLayer, { kind: 'text' }>) {
    setEditingTextId(layer.id)
    setSelected(layer.id)
    setText(layer.text)
    setColor(layer.color)
    setTextFormat({ ...(layer.format ?? defaultStoryTextFormat) })
    setTextTab('font')
    setTool('text')
  }
  function addText(value: string) {
    if (!value.trim()) return
    if (tool === 'text' && editingTextId) {
      const layer = scene.layers.find(item => item.id === editingTextId)
      if (layer?.kind === 'text') updateLayer({ ...layer, text: value.trim(), color, format: { ...textFormat } })
      setEditingTextId(null)
      setTool(null)
      setText('')
      return
    }
    addLayer({ id: crypto.randomUUID(), kind: 'text', text: value.trim(), color, format: tool === 'text' ? { ...textFormat } : undefined, ...newTransform() })
    setText('')
  }
  async function addPhoto(file: File) {
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size > 20 * 1024 * 1024 || !file.size) { setError('Chọn ảnh JPG, PNG hoặc WebP tối đa 20 MB.'); return }
    setImagePending(true); setError('')
    try {
      const image = await decodeStoryImage(file)
      images.current.set(file, image)
      const layer: StoryLayer = { id: crypto.randomUUID(), kind: 'image', file, ...newTransform() }
      addLayer(layer)
    } catch { setError('Không đọc được ảnh.') }
    finally { setImagePending(false) }
  }
  function point(event: PointerEvent<HTMLCanvasElement>): Point {
    const rect = event.currentTarget.getBoundingClientRect()
    return { x: (event.clientX - rect.left) * 720 / rect.width, y: (event.clientY - rect.top) * 1280 / rect.height }
  }
  function pointerDown(event: PointerEvent<HTMLCanvasElement>) {
    if (locked || imagePending || !ready || (tool && tool !== 'draw')) return
    const p = point(event), ctx = canvas.current?.getContext('2d')
    if (!ctx) return
    const current = gesture.current
    if (current) {
      if (!current.layer || current.points.size !== 1) return
      event.currentTarget.setPointerCapture(event.pointerId)
      current.points.set(event.pointerId, p)
      const [a, b] = [...current.points.values()]
      current.moved = true
      lastTextTap.current = null
      current.distance = Math.max(1, Math.hypot(b.x - a.x, b.y - a.y))
      current.angle = Math.atan2(b.y - a.y, b.x - a.x)
      current.baseline = scene.layers.find(layer => layer.id === current.layer?.id)
      return
    }
    if (tool === 'draw') {
      lastTextTap.current = null
      event.currentTarget.setPointerCapture(event.pointerId)
      gesture.current = { before: scene, layer: null, points: new Map([[event.pointerId, p]]), initial: p }
      setScene({ ...scene, strokes: [...scene.strokes, { color, points: [p] }] })
      return
    }
    const layer = hitLayer(ctx, scene, images.current, p.x, p.y)
    setSelected(layer?.id ?? null)
    if (!layer) { lastTextTap.current = null; return }
    event.currentTarget.setPointerCapture(event.pointerId)
    gesture.current = { before: scene, layer, points: new Map([[event.pointerId, p]]), initial: p }
  }
  function pointerMove(event: PointerEvent<HTMLCanvasElement>) {
    const g = gesture.current
    if (!g || !g.points.has(event.pointerId)) return
    const p = point(event)
    if (!g.moved && g.layer && Math.hypot(p.x - g.initial.x, p.y - g.initial.y) < 8) return
    g.moved = true
    lastTextTap.current = null
    g.points.set(event.pointerId, p)
    if (!g.layer) {
      setScene(current => ({ ...current, strokes: current.strokes.map((stroke, index) => index === current.strokes.length - 1 ? { ...stroke, points: [...stroke.points, p] } : stroke) }))
      return
    }
    let next: StoryLayer
    if (g.points.size === 2 && g.baseline && g.distance && g.angle !== undefined) {
      const [a, b] = [...g.points.values()]
      next = { ...g.baseline, scale: clamp(g.baseline.scale * Math.hypot(b.x - a.x, b.y - a.y) / g.distance, .25, 4), rotation: g.baseline.rotation + (Math.atan2(b.y - a.y, b.x - a.x) - g.angle) * 180 / Math.PI }
    } else if (g.distance) return
    else next = { ...g.layer, x: clamp(g.layer.x + p.x - g.initial.x, 0, 720), y: clamp(g.layer.y + p.y - g.initial.y, 0, 1280) }
    setScene(current => ({ ...current, layers: current.layers.map(layer => layer.id === next.id ? next : layer) }))
  }
  function pointerUp(event: PointerEvent<HTMLCanvasElement>) {
    const g = gesture.current
    if (!g || !g.points.delete(event.pointerId)) return
    if (!g.points.size) {
      gesture.current = null
      if (g.moved || !g.layer) { remember(g.before); return }
      if (g.layer.kind !== 'text') { lastTextTap.current = null; return }
      const now = performance.now()
      const previous = lastTextTap.current
      if (previous?.id === g.layer.id && now - previous.time <= 350 && Math.hypot(previous.point.x - g.initial.x, previous.point.y - g.initial.y) <= 32) {
        lastTextTap.current = null
        editText(g.layer)
      } else lastTextTap.current = { id: g.layer.id, time: now, point: g.initial }
    }
  }
  function cancelGesture() {
    const g = gesture.current
    if (g) { setScene(g.before); gesture.current = null; lastTextTap.current = null }
  }
  function undo() {
    const previous = past.at(-1)
    if (!previous) return
    setFuture(history => [...history, scene]); setPast(history => history.slice(0, -1)); setScene(previous)
  }
  function redo() {
    const next = future.at(-1)
    if (!next) return
    setPast(history => [...history, scene]); setFuture(history => history.slice(0, -1)); setScene(next)
  }
  async function publish() {
    if (locked || imagePending || musicPending || tool || controller.current || !ready || (isVideo && !videoDuration)) return
    setError('')
    const request = new AbortController()
    controller.current = request
    setRendering(true)
    try {
      const edited = scene.layers.length || scene.strokes.length || scene.filter !== 'none'
      const photo = !isVideo && edited ? await exportStoryComposition(file, scene, request.signal) : file
      const output = isVideo && (edited || videoMuted || music?.file)
        ? await renderEditedStoryVideo(file, { scene, muted: videoMuted, music: music?.file ? { file: music.file, start: music.start, duration: music.duration } : undefined }, request.signal)
        : !isVideo && music?.file ? await renderMusicStory(photo, music.file, music.start, music.duration, request.signal) : photo
      request.signal.throwIfAborted()
      const metadata: StoryMusic | undefined = music?.provider === 'jamendo' && music.trackId && music.title
        ? { provider: 'jamendo', trackId: music.trackId, title: music.title, artist: music.artist ?? '', start: music.start, duration: music.duration } : undefined
      if (music?.streamUrl && !metadata) throw new Error('Thông tin bài hát không hợp lệ. Vui lòng chọn lại.')
      if (!await onPublish(output, metadata, { scene, music, videoMuted })) setError(trUi('feed.storyMediaFailed'))
    } catch (e) {
      if (!request.signal.aborted) setError(isVideo ? trUi('feed.storyMediaFailed') : e instanceof Error ? e.message : trUi('feed.storyMediaFailed'))
    } finally { controller.current = null; setRendering(false) }
  }

  return <dialog ref={dialog} aria-label={trUi('common.ui.storyPreview')} className="fixed inset-0 m-0 box-border h-dvh max-h-none w-full max-w-none overflow-hidden border-0 bg-black p-0 text-white backdrop:bg-black" onCancel={event => { if (event.target !== event.currentTarget) return; event.preventDefault(); if (!locked && !imagePending && !musicPending) { if (tool) setTool(null); else onClose() } }}>
    <audio ref={musicAudio} preload="auto" onLoadedMetadata={previewMusic.onLoadedMetadata} onTimeUpdate={previewMusic.onTimeUpdate} onEnded={previewMusic.onEnded} onPlaying={previewMusic.onPlaying} onWaiting={previewMusic.onWaiting} onPause={previewMusic.onPause} onError={previewMusic.onError} />
    <section className="mx-auto flex box-border h-full min-h-0 w-full max-w-[min(100%,calc((100dvh_-_120px)*9/16_+_24px))] flex-col items-center gap-2 overflow-hidden px-3 py-2">
      <input ref={input} hidden type="file" accept="image/jpeg,image/png,image/webp" onChange={event => { const file = event.currentTarget.files?.[0]; event.currentTarget.value = ''; if (file) void addPhoto(file) }} />
      <header className="grid w-full shrink-0 grid-cols-[1fr_auto_1fr] items-center gap-2 pt-[env(safe-area-inset-top)]">
        <button type="button" className={icon + ' justify-self-start'} aria-label={trUi('feed.closeStory')} disabled={locked || musicPending || imagePending} onClick={onClose}><X size={23}/></button>
        <div className="flex items-center gap-2">
          <>
            <button type="button" className={icon + ' bg-white/10'} disabled={locked || !!tool || imagePending || musicPending || !past.length} aria-label="↶" onClick={undo}><Undo2 size={18}/></button>
            <button type="button" className={icon + ' bg-white/10'} disabled={locked || !!tool || imagePending || musicPending || !future.length} aria-label="↷" onClick={redo}><Redo2 size={18}/></button>
          </>
        </div>
        <button type="button" className="min-h-11 justify-self-end whitespace-nowrap rounded-full border-0 bg-transparent px-2 text-sm font-semibold text-white disabled:opacity-40 focus-visible:outline-2 focus-visible:outline-white" disabled={locked || musicPending || imagePending || !!tool} aria-label={trUi('feed.storyEditor.chooseMedia')} onClick={onBack}>{trUi('feed.storyEditor.chooseAgain')}</button>
      </header>
      <div className="relative flex min-h-0 w-full flex-1 items-center justify-center overflow-hidden @container">
        <div className="relative aspect-[9/16] h-full max-h-full max-w-full overflow-hidden rounded-xl bg-neutral-900" style={{ width: '100%', height: 'auto', maxHeight: '100%' }}>
          {isVideo && <video ref={videoRef} src={videoUrl || undefined} className="absolute inset-0 block size-full object-contain" style={{ filter: storyFilters[scene.filter] }} muted={videoMuted} playsInline preload="auto" onLoadedMetadata={event => { setVideoDuration(readVideoDuration(event.currentTarget) ?? 0); setVideoTime(0) }} onDurationChange={event => setVideoDuration(readVideoDuration(event.currentTarget) ?? 0)} onProgress={event => setVideoDuration(readVideoDuration(event.currentTarget) ?? 0)} onTimeUpdate={event => setVideoTime(event.currentTarget.currentTime)} onSeeked={event => { setVideoPlaying(!event.currentTarget.paused && event.currentTarget.readyState >= 3); previewMusic.synchronize() }} onPlaying={() => setVideoPlaying(true)} onWaiting={() => setVideoPlaying(false)} onSeeking={() => setVideoPlaying(false)} onPause={() => setVideoPlaying(false)} onEnded={() => setVideoPlaying(false)} onError={() => setError(trUi('feed.storyMediaFailed'))} />}
          <canvas ref={canvas} width={720} height={1280} aria-label="Story canvas" tabIndex={0} className={(isVideo ? 'absolute inset-0 ' : '') + 'block size-full touch-none select-none object-contain'} onPointerDown={pointerDown} onPointerMove={pointerMove} onPointerUp={pointerUp} onPointerCancel={cancelGesture} onLostPointerCapture={event => { if (gesture.current?.points.has(event.pointerId)) cancelGesture() }} onKeyDown={event => {
            if (!active || locked) return
            if (event.key === 'Enter' && active.kind === 'text' && !tool) { event.preventDefault(); editText(active); return }
            const delta = ({ ArrowLeft: [-12, 0], ArrowRight: [12, 0], ArrowUp: [0, -12], ArrowDown: [0, 12] } as Record<string, number[]>)[event.key]
            if (delta) { event.preventDefault(); updateLayer({ ...active, x: clamp(active.x + delta[0], 0, 720), y: clamp(active.y + delta[1], 0, 1280) }) }
          }} />
          <div className="absolute right-2 top-2 flex max-h-[calc(100%_-_16px)] flex-col gap-2 overflow-y-auto [scrollbar-width:none]">
            {isVideo && <button type="button" className={icon} disabled={locked} aria-label={trUi(videoMuted ? 'feed.storyEditor.enableVideoSound' : 'feed.storyEditor.muteVideoSound')} aria-pressed={videoMuted} onClick={() => setVideoMuted(value => !value)}>{videoMuted ? <VolumeX size={22}/> : <Volume2 size={22}/>}</button>}
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Aa" onClick={() => { setEditingTextId(null); setText(''); setTextFormat(defaultStoryTextFormat); setTextTab('font'); setTool('text') }}><Type size={22}/></button>
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Jamendo" onClick={() => setTool('music')}><Music2 size={22}/></button>
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Sticker" onClick={() => setTool('sticker')}><Sticker size={22}/></button>
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Filter" onClick={() => setTool('filter')}><WandSparkles size={22}/></button>
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Image" onClick={() => input.current?.click()}><ImagePlus size={22}/></button>
            <button type="button" className={icon} disabled={locked || imagePending} aria-label="Draw" onClick={() => { setSelected(null); setTool(tool === 'draw' ? null : 'draw') }}><Pencil size={22}/></button>
          </div>
          {music && <div className="absolute left-3 top-3 flex max-w-[70%] items-center gap-2 rounded-lg bg-black/70 px-3 py-2 text-xs"><Music2 size={16}/><span className="truncate">{music.title ?? music.file?.name} · {music.duration}s</span><button type="button" aria-label={trUi(previewMusic.status === 'playing' || previewMusic.status === 'loading' ? 'feed.storyEditor.muteMusic' : 'feed.storyEditor.playMusic')} onClick={previewMusic.toggle}>{previewMusic.status === 'loading' ? <LoaderCircle size={16} className="motion-safe:animate-spin"/> : previewMusic.status === 'playing' ? <Pause size={16}/> : <Play size={16}/>}</button></div>}
          {!tool && active && <div className="absolute inset-x-0 bottom-2 flex flex-wrap justify-center gap-1">
            {active && <>
              <button type="button" className={icon} disabled={locked} aria-label="−" onClick={() => updateLayer({ ...active, scale: clamp(active.scale - .15, .25, 4) })}><Minus size={18}/></button>
              <button type="button" className={icon} disabled={locked} aria-label="+" onClick={() => updateLayer({ ...active, scale: clamp(active.scale + .15, .25, 4) })}><Plus size={18}/></button>
              <button type="button" className={icon} disabled={locked} aria-label="↻" onClick={() => updateLayer({ ...active, rotation: active.rotation + 15 })}><RotateCw size={18}/></button>
              <button type="button" className={icon} disabled={locked} aria-label="Delete" onClick={() => { commit({ ...scene, layers: scene.layers.filter(layer => layer.id !== selected) }); setSelected(null) }}><Trash2 size={18}/></button>
            </>}
          </div>}
          {tool === 'draw' && <div className="absolute inset-x-0 bottom-3 flex flex-wrap justify-center gap-2">{storyColors.map(value => <button type="button" key={value} aria-label={value} className="size-8 rounded-full border-2 border-white" style={{ backgroundColor: value }} onClick={() => setColor(value)}/>)}<button type="button" className={action} onClick={() => setTool(null)}>{trUi('common.save')}</button></div>}
        </div>
        {tool === 'text' && <div className="absolute inset-0 z-20 flex min-h-0 flex-col bg-black/55 px-ui-3 py-ui-2 text-white">
          <div className="flex shrink-0 items-center justify-between">
            <button type="button" className={icon} aria-label={trUi('common.cancel')} onClick={() => setTool(null)}><X className="size-icon-lg"/></button>
            <button type="button" className="h-control-touch rounded-ui-md border-0 bg-black/40 px-ui-4 text-ui-body font-semibold text-white disabled:opacity-40" disabled={!text.trim()} onClick={() => addText(text)}>{trUi('common.save')}</button>
          </div>
          <div className="relative flex min-h-0 flex-1 items-center justify-center pl-10 pr-ui-2">
            <div className="absolute inset-y-[15%] left-0 flex w-10 items-center justify-center">
              <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-3 w-4 bg-white/40 [clip-path:polygon(0_0,100%_0,50%_100%)]"/>
              <input type="range" min={24} max={144} step={2} value={textFormat.size} aria-label={trUi('feed.storyEditor.fontSize')} className="relative h-full w-10 cursor-ns-resize appearance-none bg-transparent [direction:rtl] [writing-mode:vertical-lr] [&::-webkit-slider-thumb]:size-6 [&::-webkit-slider-thumb]:appearance-none [&::-webkit-slider-thumb]:rounded-full [&::-webkit-slider-thumb]:bg-white [&::-moz-range-thumb]:size-6 [&::-moz-range-thumb]:rounded-full [&::-moz-range-thumb]:border-0 [&::-moz-range-thumb]:bg-white" onChange={event => setTextFormat(prev => ({ ...prev, size: Number(event.target.value) }))}/>
            </div>
            <textarea autoFocus aria-label="Aa" placeholder={trUi('feed.storyEditor.enterText')} value={text} maxLength={180} rows={3} className="w-full resize-none rounded-ui-sm border-0 bg-transparent leading-tight outline-none placeholder:text-white/60" style={{ color, fontFamily: textFont.family, fontWeight: textFont.weight, fontSize: `clamp(12px, ${textFormat.size / 7.2}cqw, ${textFormat.size}px)`, textAlign: textFormat.align, backgroundColor: storyTextBackground(textFormat) }} onChange={event => setText(event.target.value)}/>
          </div>
          <div className="mx-auto flex w-full max-w-full shrink-0 flex-col items-center gap-ui-2 pb-ui-2">
            <div className="flex h-14 w-full items-center justify-start gap-ui-2 overflow-x-auto px-ui-1 [scrollbar-width:none]" onPointerDown={event => { if (event.target instanceof HTMLButtonElement) event.preventDefault() }}>
              {textTab === 'font' && storyFonts.map(font => <button type="button" key={font.id} aria-pressed={textFormat.font === font.id} className={'h-control-touch shrink-0 rounded-ui-md border-0 px-ui-3 text-ui-subtitle ' + (textFormat.font === font.id ? 'bg-white text-black' : 'bg-black/45 text-white')} style={{ fontFamily: font.family, fontWeight: font.weight }} onClick={() => setTextFormat(prev => ({ ...prev, font: font.id }))}>{font.label}</button>)}
              {textTab === 'color' && [...storyColors, '#ff833a', '#ae85ff', '#ed4040', '#8ee06b', '#ffa6ce'].map(value => <button type="button" key={value} aria-label={value} aria-pressed={color === value} className={'grid size-control-touch shrink-0 place-items-center rounded-full border-2 bg-transparent ' + (color === value ? 'border-white' : 'border-transparent')} onClick={() => setColor(value)}><span className="pointer-events-none size-8 rounded-full border border-white/40" style={{ backgroundColor: value }}/></button>)}
              {textTab === 'align' && (['left', 'center', 'right'] as const).map((align, index) => { const Icon = [AlignLeft, AlignCenter, AlignRight][index]; return <button type="button" key={align} aria-label={align} aria-pressed={textFormat.align === align} className={'grid size-control-touch shrink-0 place-items-center rounded-ui-md border-0 ' + (textFormat.align === align ? 'bg-white text-black' : 'bg-black/45 text-white')} onClick={() => setTextFormat(prev => ({ ...prev, align }))}><Icon className="size-icon-lg"/></button> })}
              {textTab === 'background' && (['none', 'dark', 'light'] as const).map(background => <button type="button" key={background} aria-label={background} aria-pressed={textFormat.background === background} className={'h-control-touch shrink-0 rounded-ui-md border-2 px-ui-4 text-ui-section font-semibold ' + (textFormat.background === background ? 'border-white' : 'border-transparent')} style={{ backgroundColor: storyTextBackground({ ...textFormat, background }), color: background === 'light' ? '#111' : '#fff' }} onClick={() => setTextFormat(prev => ({ ...prev, background }))}>Aa</button>)}
            </div>
            <div className="flex shrink-0 items-center gap-ui-1 rounded-ui-lg bg-black/60 p-ui-1 backdrop-blur-md" onPointerDown={event => event.preventDefault()}>
              {(['font', 'color', 'align', 'background'] as const).map(tab => <button type="button" key={tab} aria-label={{ font: trUi('feed.storyEditor.font'), color: trUi('feed.storyEditor.textColor'), align: trUi('feed.storyEditor.alignment'), background: trUi('feed.storyEditor.textBackground') }[tab]} aria-pressed={textTab === tab} className={'grid size-control-touch place-items-center rounded-ui-md border-0 text-white ' + (textTab === tab ? 'bg-white/20' : 'bg-transparent hover:bg-white/10')} onClick={() => setTextTab(tab)}>
                {tab === 'font' ? <span className="text-ui-section font-semibold">Aa</span> : tab === 'color' ? <span className="size-icon-lg rounded-full border-2 border-white [background:conic-gradient(#f44,#fc0,#4d6,#4cf,#95f,#f44)]"/> : tab === 'align' ? (textFormat.align === 'left' ? <AlignLeft className="size-icon-lg"/> : textFormat.align === 'right' ? <AlignRight className="size-icon-lg"/> : <AlignCenter className="size-icon-lg"/>) : <span className="relative grid size-icon-lg place-items-center"><Square className="absolute inset-0 size-full"/><span className="text-ui-caption">Aa</span></span>}
              </button>)}
            </div>
          </div>
        </div>}
        {(tool === 'sticker' || tool === 'filter') && <div className="absolute inset-x-0 bottom-0 z-20 mx-auto max-w-lg rounded-t-2xl bg-background p-4 text-foreground">
          <button type="button" className="mb-3 grid size-10 place-items-center rounded-full border-0 bg-muted" aria-label={trUi('common.cancel')} onClick={() => setTool(null)}><X size={20}/></button>
          {tool === 'sticker' ? <div className="grid grid-cols-6 gap-2">{['❤️','😂','😍','🔥','✨','🌸','🎉','💯','😎','🥰','☀️','🌈'].map(value => <button type="button" key={value} className="rounded-lg border-0 bg-muted p-2 text-2xl" onClick={() => addText(value)}>{value}</button>)}</div> : <div className="grid grid-cols-4 gap-2">{(['none','warm','mono','vivid'] as StoryFilter[]).map((value,index) => <button type="button" key={value} aria-label={value} className="grid min-h-14 place-items-center rounded-lg border-0 bg-muted text-xl" onClick={() => { commit({ ...scene, filter: value }); setTool(null) }}>{['◻','☀','◐','✦'][index]}</button>)}</div>}
        </div>}
        {<div hidden={tool !== 'music'} className="absolute inset-x-0 bottom-0 z-30 mx-auto max-h-[90%] max-w-lg overflow-y-auto rounded-t-2xl bg-background p-3 text-foreground">
          <div className="mb-2 flex justify-end"><button type="button" className="grid size-11 place-items-center rounded-full border-0 bg-muted" aria-label={trUi('common.cancel')} disabled={musicPending} onClick={() => setTool(null)}><X size={20}/></button></div>
          <StoryMusicEditor videoDuration={isVideo ? videoDuration : undefined} saved={music} disabled={locked} active={tool === 'music'} onChange={selection => { setMusic(selection); previewMusic.select(selection) }} onPendingChange={setMusicPending} onDone={() => setTool(null)} />
        </div>}
      </div>
      {isVideo && <div className="flex w-full shrink-0 items-center gap-2">
        <button type="button" className={icon} disabled={locked || !!tool || !videoDuration} aria-label={trUi(videoPlaying ? 'common.ui.pause' : 'feed.storyEditor.playVideo')} onClick={() => { const video = videoRef.current; if (!video) return; if (!video.paused) video.pause(); else { if (video.ended) video.currentTime = 0; void video.play().catch(() => setError(trUi('feed.storyMediaFailed'))) } }}>{videoPlaying ? <Pause size={18}/> : <Play size={18}/>}</button>
        <input className="min-w-0 flex-1 accent-white" type="range" aria-label={trUi('feed.storyEditor.startPosition')} min={0} max={videoDuration || 1} step={.1} value={Math.min(videoTime, videoDuration)} disabled={locked || !videoDuration || !!tool} onChange={event => { const video = videoRef.current; if (video) { video.currentTime = Number(event.currentTarget.value); setVideoTime(video.currentTime) } }}/>
        <span className="text-xs tabular-nums">{Math.floor(videoTime)} / {Math.floor(videoDuration)}s</span>
      </div>}
      {music && previewMusic.status === 'error' && <p role="status" className="m-0 text-xs text-white/80">{trUi('feed.storyEditor.previewMusicFailed')}</p>}
      {(error || fileError) && <p role="alert" className="m-0 text-sm text-red-400">{error || fileError}</p>}
      <div data-slot="story-editor-actions" className="relative flex w-full shrink-0 items-center justify-center gap-2 pb-[env(safe-area-inset-bottom)]">
        {rendering && <button type="button" className={icon + ' absolute -top-12 right-0'} aria-label={trUi('common.cancel')} onClick={() => controller.current?.abort()}><X size={20}/></button>}
        <Button type="button" size="lg" className="group h-11 w-full min-w-0 rounded-full px-3 motion-safe:transition-[transform,background-color,box-shadow] motion-safe:duration-200 motion-safe:ease-out motion-safe:hover:shadow-md motion-safe:active:scale-[0.98] focus-visible:ring-offset-black" disabled={locked || imagePending || musicPending || !!tool || !ready || (isVideo && !videoDuration)} aria-busy={locked} onClick={() => void publish()}>{locked ? <LoaderCircle size={18} className="motion-safe:animate-spin" aria-hidden="true"/> : <Send size={18} className="motion-safe:transition-transform motion-safe:duration-200 motion-safe:group-hover:translate-x-0.5 motion-safe:group-hover:-translate-y-0.5" aria-hidden="true"/>}{locked ? trUi('feed.posting') : trUi('feed.publishStory')}</Button>
      </div>
    </section>
    {confirmExit && onCancelExit && onDiscard && onSaveDraft && <StoryDraftExit onCancel={onCancelExit} onDiscard={onDiscard} onSave={() => onSaveDraft({ scene, music, videoMuted })} />}
  </dialog>
}