import { storyProgress, videoDuration } from './storyTimeline'

/** Paint from the actual media clock, without scheduling React renders.
 * For legacy recordings lacking a duration, a finite seekable end is a provisional duration.
 */
export function bindStoryVideoProgress(video: HTMLVideoElement, bar: HTMLElement, onElapsed?: (seconds: number) => void): () => void {
  let frame: number | null = null
  function paint() {
    const time = Number.isFinite(video.currentTime) ? Math.max(0, video.currentTime) : 0
    const duration = videoDuration(video)
    const progress = video.ended ? 1 : duration ? storyProgress(time, duration) : .2
    bar.style.transform = `scaleX(${progress})`
    // Unknown duration is explicitly indeterminate; never invent an end time.
    bar.dataset.indeterminate = String(!duration && !video.ended)
    onElapsed?.(time)
  }
  function stop() {
    if (frame !== null) window.cancelAnimationFrame(frame)
    frame = null
    paint()
  }
  function tick() {
    frame = null
    paint()
    if (!video.paused && !video.ended) frame = window.requestAnimationFrame(tick)
  }
  function start() {
    if (frame === null && !video.paused && !video.ended) tick()
  }
  const updates = ['loadedmetadata', 'durationchange', 'timeupdate', 'seeking', 'seeked', 'progress']
  const stops = ['pause', 'waiting', 'ended', 'emptied', 'error']
  for (const event of updates) video.addEventListener(event, paint)
  for (const event of stops) video.addEventListener(event, stop)
  video.addEventListener('playing', start)
  paint()
  start()
  return () => {
    if (frame !== null) window.cancelAnimationFrame(frame)
    for (const event of updates) video.removeEventListener(event, paint)
    for (const event of stops) video.removeEventListener(event, stop)
    video.removeEventListener('playing', start)
  }
}
