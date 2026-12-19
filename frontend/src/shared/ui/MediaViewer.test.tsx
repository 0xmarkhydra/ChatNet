// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import MediaViewer from './MediaViewer'

const mounted: Array<() => void> = []

afterEach(() => {
  for (const cleanup of mounted.splice(0)) cleanup()
  document.body.innerHTML = ''
  vi.unstubAllGlobals()
})

it('keeps keyboard focus inside the media dialog and restores it on close', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const opener = document.createElement('button')
  document.body.append(opener)
  opener.focus()
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  mounted.push(() => { act(() => root.unmount()); host.remove() })
  const onClose = vi.fn()
  await act(async () => {
    root.render(<MediaViewer
      items={[{ storageRef: 'test', name: 'Ảnh thử', sizeBytes: 10, contentType: 'image/png', kind: 'image', url: '/test.png' }]}
      activeIndex={0}
      onChange={vi.fn()}
      onClose={onClose}
    />)
  })
  const dialog = document.querySelector('[role="dialog"]') as HTMLElement
  expect(dialog.querySelector('[data-slot="media-caption"]')).toBeNull()
  const controls = Array.from(dialog.querySelectorAll<HTMLElement>('a[href], button'))
  expect(controls[1].getAttribute('aria-label')).toBe('Tải ảnh')
  expect(document.activeElement).toBe(controls[2])

  controls[2].dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true }))
  expect(document.activeElement).toBe(controls[0])
  controls[0].dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', shiftKey: true, bubbles: true, cancelable: true }))
  expect(document.activeElement).toBe(controls[2])

  await act(async () => root.unmount())
  mounted.pop()
  expect(document.activeElement).toBe(opener)
})

it('does not lock background scrolling or capture keys with no active media item', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const opener = document.createElement('button')
  document.body.append(opener)
  opener.focus()
  document.body.style.overflow = 'auto'
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  mounted.push(() => { act(() => root.unmount()); host.remove() })
  const onClose = vi.fn()
  await act(async () => {
    root.render(<MediaViewer items={[]} activeIndex={0} onChange={vi.fn()} onClose={onClose} />)
  })
  expect(document.querySelector('.media-viewer-backdrop')).toBeNull()
  expect(document.body.style.overflow).toBe('auto')
  const escape = new KeyboardEvent('keydown', { key: 'Escape', bubbles: true, cancelable: true })
  opener.dispatchEvent(escape)
  expect(escape.defaultPrevented).toBe(false)
  expect(onClose).not.toHaveBeenCalled()
  expect(document.activeElement).toBe(opener)
  await act(async () => root.unmount())
  mounted.pop()
  document.body.style.overflow = ''
})

it('preserves video keyboard shortcuts while keeping video focus inside the modal', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  mounted.push(() => { act(() => root.unmount()); host.remove() })
  const onChange = vi.fn()
  await act(async () => {
    root.render(<MediaViewer
      items={[
        { storageRef: 'first', name: 'First.mp4', sizeBytes: 10, contentType: 'video/mp4', kind: 'video', url: '/first.mp4' },
        { storageRef: 'second', name: 'Second.mp4', sizeBytes: 10, contentType: 'video/mp4', kind: 'video', url: '/second.mp4' },
      ]}
      activeIndex={1}
      onChange={onChange}
      onClose={vi.fn()}
    />)
  })
  const dialog = document.querySelector('[role="dialog"]') as HTMLElement
  const player = dialog.querySelector('video') as HTMLVideoElement
  const original = dialog.querySelector('a') as HTMLAnchorElement
  player.tabIndex = 0 // jsdom does not expose native media-control tab stops
  player.focus()
  expect(player.getAttribute('aria-label')).toBe('Video: Second.mp4')
  const arrow = new KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true, cancelable: true })
  player.dispatchEvent(arrow)
  expect(arrow.defaultPrevented).toBe(false)
  expect(onChange).not.toHaveBeenCalled()

  player.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true }))
  expect(document.activeElement).toBe(original)
  original.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true, cancelable: true }))
  expect(onChange).toHaveBeenCalledWith(0)

  await act(async () => root.unmount())
  mounted.pop()
})

it.each(['image', 'video'] as const)('recovers fullscreen %s only after its source changes', async (kind) => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const viewportPrototype = HTMLDivElement.prototype
  const scrollTo = Object.getOwnPropertyDescriptor(viewportPrototype, 'scrollTo')
  Object.defineProperty(viewportPrototype, 'scrollTo', { configurable: true, value: vi.fn() })
  mounted.push(() => {
    act(() => root.unmount())
    host.remove()
    if (scrollTo) Object.defineProperty(viewportPrototype, 'scrollTo', scrollTo)
    else Reflect.deleteProperty(viewportPrototype, 'scrollTo')
  })
  const onChange = vi.fn()
  const onClose = vi.fn()
  const other = { storageRef: 'other', name: 'Other', sizeBytes: 10, contentType: 'image/png', kind: 'image' as const, url: '/other.png' }
  const render = async (url: string) => act(async () => root.render(<MediaViewer
    variant="fullscreen"
    items={[other, { storageRef: 'item', name: 'Media', sizeBytes: 10, contentType: kind === 'video' ? 'video/mp4' : 'image/png', kind, url }]}
    activeIndex={1}
    onChange={onChange}
    onClose={onClose}
  />))

  await render('/old')
  const slide = document.querySelector('[data-slot="media-slide"][aria-hidden="false"]')!
  const media = () => slide.querySelector(kind === 'video' ? 'video' : 'img')
  const original = media()!
  await render('/old')
  expect(media()).toBe(original)
  await act(async () => original.dispatchEvent(new Event('error')))
  expect(slide.querySelector('[role="alert"]')).not.toBeNull()
  await render('/old')
  expect(slide.querySelector('[role="alert"]')).not.toBeNull()
  expect(media()).toBeNull()

  await render('/fresh')
  expect(document.querySelector('[data-slot="media-slide"][aria-hidden="false"]')).toBe(slide)
  const fresh = media()!
  expect(fresh?.getAttribute('src')).toBe('/fresh')
  expect(slide.querySelector('[role="alert"]')).toBeNull()

  await render('/newer')
  await act(async () => fresh.dispatchEvent(new Event('error')))
  expect(media()?.getAttribute('src')).toBe('/newer')
  expect(slide.querySelector('[role="alert"]')).toBeNull()
  expect(onChange).not.toHaveBeenCalled()
  expect(onClose).not.toHaveBeenCalled()
})
