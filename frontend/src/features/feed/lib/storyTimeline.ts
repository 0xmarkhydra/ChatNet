// Duration in seconds; video clock is authoritative, music is a bounded segment.
export const STORY_MUSIC_MAX_SECONDS = 300
export const STORY_IMAGE_MUSIC_MAX_SECONDS = 15
export function finiteDuration(value: number): number | undefined {
  return Number.isFinite(value) && value > 0 ? value : undefined
}
export function videoDuration(video: Pick<HTMLVideoElement, 'duration' | 'seekable'>): number | undefined {
  const duration = finiteDuration(video.duration)
  if (duration !== undefined) return duration
  try { return video.seekable.length ? finiteDuration(video.seekable.end(video.seekable.length - 1)) : undefined } catch { return undefined }
}
export function storyMusicSegment(trackLength: number, requested: number, start: number, videoLength?: number) {
  const limit = videoLength === undefined ? STORY_IMAGE_MUSIC_MAX_SECONDS : Math.min(videoLength, STORY_MUSIC_MAX_SECONDS)
  const duration = Math.max(0, Math.min(finiteDuration(trackLength) ?? 0, finiteDuration(requested) ?? 0, limit))
  return { duration, start: Math.max(0, Math.min(Number.isFinite(start) ? start : 0, (finiteDuration(trackLength) ?? 0) - duration)) }
}
export function storyProgress(elapsed: number, duration: number | undefined) {
  return duration && Number.isFinite(elapsed) ? Math.max(0, Math.min(1, elapsed / duration)) : 0
}
export function storyAudioPosition(start: number, duration: number, elapsed: number): number | undefined {
  return Number.isFinite(elapsed) && elapsed >= 0 && elapsed < duration ? start + elapsed : undefined
}
