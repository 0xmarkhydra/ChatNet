// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import NewsfeedCamera from './NewsfeedCamera'
import { UiLocaleContext } from '@/shared/i18n/locale'

it('uses real camera capture metadata only for the shutter, releases tracks, and keeps gallery and text alternatives', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const previousMediaDevices = Object.getOwnPropertyDescriptor(navigator, 'mediaDevices')
  const stop = vi.fn()
  const getUserMedia = vi.fn(async () => ({ getTracks: () => [{ stop }] } as unknown as MediaStream))
  Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getUserMedia } })
  vi.spyOn(HTMLMediaElement.prototype, 'play').mockResolvedValue()
  vi.spyOn(HTMLVideoElement.prototype, 'videoWidth', 'get').mockReturnValue(1280)
  vi.spyOn(HTMLVideoElement.prototype, 'videoHeight', 'get').mockReturnValue(720)
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ translate: vi.fn(), scale: vi.fn(), drawImage: vi.fn() } as unknown as CanvasRenderingContext2D)
  let completeCapture: BlobCallback | undefined
  const encode = vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation(callback => { completeCapture = callback })
  const createObjectURL = vi.fn(() => 'blob:camera-preview')
  const revokeObjectURL = vi.fn()
  vi.stubGlobal('URL', Object.assign(class extends URL {}, { createObjectURL, revokeObjectURL }))
  const onSelect = vi.fn()
  const onWrite = vi.fn()
  const host = document.createElement('div')
  const root = createRoot(host)
  const button = (name: string) => [...host.querySelectorAll('button')].find(el => el.getAttribute('aria-label') === name || el.textContent === name)!
  try {
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><NewsfeedCamera onSelect={onSelect} onWrite={onWrite} /></UiLocaleContext.Provider>))
    expect(getUserMedia).toHaveBeenCalledWith(expect.objectContaining({ audio: false }))
    act(() => {
      button('Take photo').click()
      button('Take photo').click()
    })
    expect(encode).toHaveBeenCalledTimes(1)
    act(() => completeCapture!(new Blob(['photo'], { type: 'image/jpeg' })))
    expect(host.querySelector('img')?.getAttribute('src')).toBe('blob:camera-preview')
    expect(stop).toHaveBeenCalled()
    act(() => button('Use photo').click())
    expect(onSelect).toHaveBeenLastCalledWith([expect.any(File)], expect.any(String))
    await act(async () => button('Retake').click())
    expect(getUserMedia).toHaveBeenCalledTimes(2)
    expect(revokeObjectURL).toHaveBeenCalledWith('blob:camera-preview')

    act(() => button('Take photo').click())
    const staleCapture = completeCapture!
    const switchButton = host.querySelector<HTMLButtonElement>('button[aria-label="Switch camera"]')!
    await act(async () => switchButton.click())
    expect(getUserMedia).toHaveBeenCalledTimes(3)
    act(() => staleCapture(new Blob(['stale'], { type: 'image/jpeg' })))
    expect(host.querySelector('img')).toBeNull()
    expect(createObjectURL).toHaveBeenCalledTimes(1)

    act(() => button('Take photo').click())
    act(() => completeCapture!(null))
    expect(button('Try again')).toBeDefined()
    await act(async () => button('Try again').click())
    expect(getUserMedia).toHaveBeenCalledTimes(4)
    const gallery = host.querySelector('input[type=file]')!
    const file = new File(['gallery'], 'gallery.jpg', { type: 'image/jpeg' })
    Object.defineProperty(gallery, 'files', { configurable: true, value: [file] })
    act(() => gallery.dispatchEvent(new Event('change', { bubbles: true })))
    expect(onSelect).toHaveBeenLastCalledWith([file])
    act(() => button('Write a post').click())
    expect(onWrite).toHaveBeenCalledTimes(1)
  } finally {
    act(() => root.unmount())
    if (previousMediaDevices) Object.defineProperty(navigator, 'mediaDevices', previousMediaDevices)
    else Reflect.deleteProperty(navigator, 'mediaDevices')
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  }
})

it('detaches a failed camera preview immediately, stops tracks once, and cleans up a late acquisition', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const previousMediaDevices = Object.getOwnPropertyDescriptor(navigator, 'mediaDevices')
  const stopFirst = vi.fn()
  const stopLate = vi.fn()
  const firstStream = { getTracks: () => [{ stop: stopFirst }] } as unknown as MediaStream
  const lateStream = { getTracks: () => [{ stop: stopLate }] } as unknown as MediaStream
  let release!: (stream: MediaStream) => void
  const pending = new Promise<MediaStream>(resolve => { release = resolve })
  const getUserMedia = vi.fn().mockResolvedValueOnce(firstStream).mockReturnValueOnce(pending)
  Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getUserMedia } })
  vi.spyOn(HTMLMediaElement.prototype, 'play').mockRejectedValueOnce(new Error('Playback failed'))
  const host = document.createElement('div')
  const root = createRoot(host)
  let mounted = true
  try {
    await act(async () => root.render(<UiLocaleContext.Provider value={{ locale: 'en' }}><NewsfeedCamera onSelect={vi.fn()} onWrite={vi.fn()} /></UiLocaleContext.Provider>))
    const video = host.querySelector('video')!
    expect(stopFirst).toHaveBeenCalledTimes(1)
    expect(video.srcObject).toBeNull()
    const retry = [...host.querySelectorAll('button')].find(el => el.textContent === 'Try again')!
    await act(async () => retry.click())
    expect(getUserMedia).toHaveBeenCalledTimes(2)
    expect(stopFirst).toHaveBeenCalledTimes(1)
    act(() => root.unmount())
    mounted = false
    await act(async () => release(lateStream))
    expect(stopLate).toHaveBeenCalledTimes(1)
    expect(video.srcObject).toBeNull()
  } finally {
    if (mounted) act(() => root.unmount())
    if (previousMediaDevices) Object.defineProperty(navigator, 'mediaDevices', previousMediaDevices)
    else Reflect.deleteProperty(navigator, 'mediaDevices')
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
  }
})
