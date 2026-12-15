// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import MediaAttachmentsView from './MediaAttachmentsView'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

afterEach(() => {
  document.body.innerHTML = ''
})

it('renders unavailable file attachments as text instead of broken links', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  await act(async () => {
    root.render(<MediaAttachmentsView items={[
      { storageRef: 'pending', name: 'Đang tải lên.pdf', sizeBytes: 1024, contentType: 'application/pdf', kind: 'file' },
      { storageRef: 'ready', name: 'Đã tải lên.pdf', sizeBytes: 2048, contentType: 'application/pdf', kind: 'file', url: '/attachments/file.pdf' },
    ]} />)
  })

  const cards = host.querySelectorAll('.media-file-card')
  expect(cards).toHaveLength(2)
  expect(cards[0].tagName).toBe('DIV')
  expect(cards[0].textContent).toContain('Đang tải lên.pdf')
  expect(cards[1].tagName).toBe('A')
  expect(cards[1].getAttribute('href')).toBe('/attachments/file.pdf')

  await act(async () => root.unmount())
})

it('labels embedded audio and video players by filename', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  await act(async () => {
    root.render(<MediaAttachmentsView items={[
      { storageRef: 'video', name: 'Chuyến đi.mp4', sizeBytes: 2048, contentType: 'video/mp4', kind: 'video', url: '/video.mp4' },
      { storageRef: 'audio', name: 'Tin nhắn.wav', sizeBytes: 1024, contentType: 'audio/wav', kind: 'audio', url: '/audio.wav' },
    ]} />)
  })
  expect(host.querySelector('video')?.getAttribute('aria-label')).toBe('Video: Chuyến đi.mp4')
  expect(host.querySelector('audio')?.getAttribute('aria-label')).toBe('Âm thanh: Tin nhắn.wav')
  await act(async () => root.unmount())
})

it('opens post videos without native controls and preserves the element across rerenders', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onOpen = vi.fn()
  const items = [{ storageRef: 'video', name: 'clip.mp4', sizeBytes: 2048, contentType: 'video/mp4', kind: 'video' as const, url: '/video.mp4' }]
  await act(async () => root.render(<MediaAttachmentsView items={items} layout="carousel" deferVideo onImageClick={onOpen} />))
  const video = host.querySelector('video')!
  expect(video.controls).toBe(false)
  expect(video.preload).toBe('metadata')
  Object.defineProperty(video, 'duration', { configurable: true, value: 65 })
  await act(async () => video.dispatchEvent(new Event('durationchange')))
  expect(host.textContent).toContain('1:05')
  await act(async () => host.querySelector('button')!.click())
  expect(onOpen).toHaveBeenCalledWith(0)
  await act(async () => root.render(<MediaAttachmentsView items={[{ ...items[0] }]} layout="carousel" deferVideo onImageClick={onOpen} />))
  expect(host.querySelector('video')).toBe(video)
  expect(video.controls).toBe(false)
  await act(async () => root.render(<MediaAttachmentsView items={items} deferVideo />))
  expect(host.querySelector('video')?.controls).toBe(true)
  expect(host.querySelector('video')?.preload).toBe('none')
  await act(async () => root.unmount())
})

it('keeps removable attachment controls in the same carousel slot for one or multiple images', async () => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onRemove = vi.fn()
  const items = [
    { storageRef: 'one', name: 'one.png', sizeBytes: 1024, contentType: 'image/png', kind: 'image' as const, url: '/one.png' },
    { storageRef: 'two', name: 'two.png', sizeBytes: 1024, contentType: 'image/png', kind: 'image' as const, url: '/two.png' },
  ]
  for (const attachments of [items.slice(0, 1), items]) {
    await act(async () => root.render(<MediaAttachmentsView items={attachments} layout="carousel" pending onRemove={onRemove} />))
    const carousel = host.querySelector('[data-slot="post-media-carousel"]')
    expect(carousel?.classList.contains('media-carousel')).toBe(true)
    const removeButtons = carousel?.querySelectorAll('.media-carousel-remove')
    expect(removeButtons).toHaveLength(attachments.length)
    await act(async () => (removeButtons?.[0] as HTMLButtonElement).click())
    expect(onRemove).toHaveBeenLastCalledWith(0)
  }
  await act(async () => root.unmount())
})
