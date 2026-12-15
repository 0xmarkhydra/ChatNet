import { describe, expect, it } from 'vitest'
import { storyMusicSegment, storyAudioPosition, storyProgress, videoDuration } from './storyTimeline'

describe('shared Story timeline policy', () => {
  it('matches music to video up to the available track duration', () => {
    expect(storyMusicSegment(120, 30, 100, 30)).toEqual({ duration: 30, start: 90 })
    expect(storyMusicSegment(15, 30, 0, 30)).toEqual({ duration: 15, start: 0 })
    expect(storyMusicSegment(120, 30, 0, 10)).toEqual({ duration: 10, start: 0 })
    expect(storyMusicSegment(120, 30, 0)).toEqual({ duration: 15, start: 0 })
    expect(storyMusicSegment(500, 500, 0, 500)).toEqual({ duration: 300, start: 0 })
    expect(storyMusicSegment(NaN, 30, 10, 30)).toEqual({ duration: 0, start: 0 })
  })
  it('uses video elapsed rather than song elapsed and does not loop', () => {
    expect(storyProgress(15, 30)).toBe(.5)
    expect(storyAudioPosition(20, 15, 3)).toBe(23)
    expect(storyAudioPosition(20, 15, 15)).toBeUndefined()
    expect(storyProgress(30, 30)).toBe(1)
  })
  it('can use a finite seekable end for missing duration', () => {
    const seekable = { length: 1, start: () => 0, end: () => 30 }
    expect(videoDuration({ duration: Infinity, seekable })).toBe(30)
    expect(videoDuration({ duration: 20, seekable })).toBe(20)
    expect(videoDuration({ duration: NaN, seekable: {...seekable, end: () => Infinity} })).toBeUndefined()
  })
})
