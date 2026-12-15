import { decodeStoryImage, paintStory, paintStoryLayers, type StoryComposition } from '../lib/storyEditorLayers'
import { videoDuration } from '../lib/storyTimeline'

type Options = {
  scene: StoryComposition
  muted: boolean
  music?: { file: File; start: number; duration: number }
}

function waitForVideo(video: HTMLVideoElement, signal: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const timer = window.setTimeout(() => finish(new Error('Video decode timeout')), 15000)
    function cleanup() {
      window.clearTimeout(timer)
      video.removeEventListener('loadeddata', loaded)
      video.removeEventListener('error', failed)
      signal.removeEventListener('abort', aborted)
    }
    function finish(error?: unknown) { cleanup(); if (error) reject(error); else resolve() }
    const loaded = () => finish()
    const failed = () => finish(new Error('Video decode failed'))
    const aborted = () => finish(signal.reason ?? new DOMException('Aborted', 'AbortError'))
    video.addEventListener('loadeddata', loaded, { once: true })
    video.addEventListener('error', failed, { once: true })
    signal.addEventListener('abort', aborted, { once: true })
    if (signal.aborted) aborted()
    else if (video.readyState >= 2) loaded()
  })
}

/** Render the same composition as the preview. Muted source video never enters the audio graph. */
export async function renderEditedStoryVideo(file: File, { scene, muted, music }: Options, signal: AbortSignal): Promise<File> {
  signal.throwIfAborted()
  const hasEdits = Boolean(scene.layers.length || scene.strokes.length || scene.filter !== 'none')
  if (!hasEdits && !muted && !music) return file
  if (!window.MediaRecorder || !HTMLCanvasElement.prototype.captureStream) throw new Error('Video export unavailable')

  const withAudio = !muted || Boolean(music)
  const mime = (withAudio
    ? ['video/mp4', 'video/webm;codecs=vp9,opus', 'video/webm;codecs=vp8,opus', 'video/webm']
    : ['video/mp4', 'video/webm;codecs=vp9', 'video/webm;codecs=vp8', 'video/webm']
  ).find(type => MediaRecorder.isTypeSupported(type))
  if (!mime) throw new Error('Video export format unavailable')
  const video = document.createElement('video')
  video.playsInline = true
  video.preload = 'auto'
  const url = URL.createObjectURL(file)
  let context: AudioContext | undefined
  let source: AudioBufferSourceNode | undefined
  let destination: MediaStreamAudioDestinationNode | undefined
  let stream: MediaStream | undefined
  let recorder: MediaRecorder | undefined
  let frame: number | null = null
  const useVideoFrames = typeof video.requestVideoFrameCallback === 'function' && typeof video.cancelVideoFrameCallback === 'function'
  function cancelFrame() {
    if (frame === null) return
    if (useVideoFrames) video.cancelVideoFrameCallback(frame)
    else cancelAnimationFrame(frame)
    frame = null
  }
  try {
    // Resume in the publishing gesture, before asynchronous media decoding.
    if (withAudio) {
      context = new AudioContext()
      await context.resume()
    }
    signal.throwIfAborted()
    video.src = url
    video.muted = muted
    const images = new Map<File, HTMLImageElement>()
    const [, , buffer] = await Promise.all([
      waitForVideo(video, signal),
      Promise.all(scene.layers.map(async layer => {
        if (layer.kind === 'image') images.set(layer.file, await decodeStoryImage(layer.file))
      })),
      music && context ? music.file.arrayBuffer().then(bytes => context!.decodeAudioData(bytes)) : Promise.resolve(undefined),
    ])
    signal.throwIfAborted()
    const lengthSeconds = videoDuration(video)
    if (!lengthSeconds || !video.videoWidth || !video.videoHeight) throw new Error('Invalid video duration')
    const canvas = document.createElement('canvas')
    // Keep original aspect ratio when only muting or mixing audio.
    const scale = Math.min(1, 1920 / Math.max(video.videoWidth, video.videoHeight))
    canvas.width = hasEdits ? 720 : Math.max(2, Math.round(video.videoWidth * scale / 2) * 2)
    canvas.height = hasEdits ? 1280 : Math.max(2, Math.round(video.videoHeight * scale / 2) * 2)
    const drawing = canvas.getContext('2d')
    if (!drawing) throw new Error('Canvas unavailable')
    // Layers and strokes are static over the clip. Rasterize them once, not on every video frame.
    const overlay = scene.layers.length || scene.strokes.length ? document.createElement('canvas') : undefined
    if (overlay) {
      overlay.width = canvas.width; overlay.height = canvas.height
      const overlayContext = overlay.getContext('2d')
      if (!overlayContext) throw new Error('Canvas overlay unavailable')
      paintStoryLayers(overlayContext, scene, images)
    }
    const backgroundScene: StoryComposition = { ...scene, layers: [], strokes: [] }
    function paint() {
      if (hasEdits) {
        paintStory(drawing!, video, backgroundScene, images)
        if (overlay) drawing!.drawImage(overlay, 0, 0)
      } else drawing!.drawImage(video, 0, 0, canvas.width, canvas.height)
    }
    paint()
    stream = canvas.captureStream(25)
    if (context) {
      destination = context.createMediaStreamDestination()
      if (!muted) context.createMediaElementSource(video).connect(destination)
      if (music && buffer) {
        const length = Math.min(music.duration, buffer.duration - music.start, lengthSeconds)
        if (!Number.isFinite(length) || length <= 0 || music.start < 0) throw new Error('Invalid music segment')
        source = context.createBufferSource()
        source.buffer = buffer
        source.connect(destination)
      }
      for (const track of destination.stream.getAudioTracks()) stream.addTrack(track)
    }
    recorder = new MediaRecorder(stream, { mimeType: mime, videoBitsPerSecond: 2_500_000 })
    const activeRecorder = recorder
    const chunks: Blob[] = []
    const blob = await new Promise<Blob>((resolve, reject) => {
      let settled = false
      let totalBytes = 0
      let lastPaint = -Infinity
      let lastTime = 0
      let lastProgress = performance.now()
      function cleanup() {
        cancelFrame()
        video.removeEventListener('ended', ended)
        video.removeEventListener('error', failed)
        signal.removeEventListener('abort', aborted)
        document.removeEventListener('visibilitychange', visibilityChanged)
        window.clearInterval(watchdog)
        activeRecorder.ondataavailable = null
        activeRecorder.onstop = null
        activeRecorder.onerror = null
      }
      function fail(error: unknown) {
        if (settled) return
        settled = true
        cleanup()
        reject(error)
      }
      function ended() {
        if (settled) return
        try {
          cancelFrame()
          paint()
          if (activeRecorder.state !== 'inactive') activeRecorder.stop()
          else fail(new Error('Video ended before recording began'))
        } catch (error) { fail(error) }
      }
      function failed() { fail(new Error('Video export failed')) }
      function aborted() { fail(signal.reason ?? new DOMException('Aborted', 'AbortError')) }
      function visibilityChanged() {
        // Background throttling can silently produce frozen video with live audio.
        if (document.hidden) fail(new Error('Video export interrupted while page is hidden'))
      }
      function tick(now = performance.now()) {
        frame = null
        if (settled || video.ended) return
        try {
          if (useVideoFrames || now - lastPaint >= 32) { paint(); lastPaint = now }
          frame = useVideoFrames ? video.requestVideoFrameCallback(tick) : requestAnimationFrame(tick)
        } catch (error) { fail(error) }
      }
      const watchdog = window.setInterval(() => {
        if (video.currentTime > lastTime + .01) { lastTime = video.currentTime; lastProgress = performance.now() }
        else if (performance.now() - lastProgress > 15000) fail(new Error('Video export stalled'))
      }, 1000)
      activeRecorder.ondataavailable = event => {
        if (!event.data.size) return
        totalBytes += event.data.size
        if (totalBytes > 150 * 1024 * 1024) { fail(new Error('Exported video exceeds size limit')); return }
        chunks.push(event.data)
      }
      activeRecorder.onerror = failed
      activeRecorder.onstop = () => {
        if (settled) return
        settled = true
        cleanup()
        resolve(new Blob(chunks, { type: activeRecorder.mimeType.split(';')[0] }))
      }
      video.addEventListener('ended', ended, { once: true })
      video.addEventListener('error', failed, { once: true })
      signal.addEventListener('abort', aborted, { once: true })
      document.addEventListener('visibilitychange', visibilityChanged)
      if (signal.aborted) { aborted(); return }
      if (document.hidden) { visibilityChanged(); return }
      void video.play().then(() => {
        if (settled) return
        try {
          activeRecorder.start(250)
          if (source && music && buffer) source.start(0, music.start, Math.min(music.duration, buffer.duration - music.start, lengthSeconds))
          tick()
        } catch (error) { fail(error) }
      }).catch(fail)
    })
    signal.throwIfAborted()
    if (!blob.size || blob.size > 150 * 1024 * 1024) throw new Error('Invalid exported video size')
    const type = blob.type === 'video/mp4' ? 'video/mp4' : 'video/webm'
    return new File([blob], type === 'video/mp4' ? 'edited-story.mp4' : 'edited-story.webm', { type })
  } finally {
    cancelFrame()
    video.pause()
    if (recorder && recorder.state !== 'inactive') recorder.stop()
    try { source?.stop() } catch { /* already ended */ }
    stream?.getTracks().forEach(track => track.stop())
    destination?.stream.getTracks().forEach(track => track.stop())
    video.removeAttribute('src')
    video.load()
    URL.revokeObjectURL(url)
    await context?.close().catch(() => {})
  }
}
