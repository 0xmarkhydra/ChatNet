// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import StoryComposer from './StoryComposer'
import { emptyComposition } from '../lib/storyEditorLayers'
import { renderEditedStoryVideo } from '../utils/renderEditedStoryVideo'
import type { StoryEditorDraft } from '../types'

vi.mock('../utils/renderEditedStoryVideo', () => ({ renderEditedStoryVideo: vi.fn() }))
const exported = new File(['silent'], 'edited-story.webm', { type: 'video/webm' })
const file = new File(['video'], 'clip.mp4', { type: 'video/mp4' })
let host: HTMLDivElement
let root: Root
const publish = vi.fn(async () => true)
const save = vi.fn(async () => {})
const close = vi.fn()
const click = async (selector: string) => {
  const button = host.querySelector<HTMLButtonElement>(selector)
  expect(button).not.toBeNull()
  expect(button!.disabled).toBe(false)
  await act(async () => button!.click())
}
async function render(initialEditor?: StoryEditorDraft, confirmExit = false) {
  await act(async () => root.render(<StoryComposer file={file} busy={false} initialEditor={initialEditor}
    confirmExit={confirmExit} onCancelExit={close} onDiscard={close} onSaveDraft={save}
    onPublish={publish} onBack={close} onClose={close} onChangeFile={close}/>))
  const video = host.querySelector('video')!
  Object.defineProperty(video, 'duration', { configurable: true, value: 10 })
  await act(async () => video.dispatchEvent(new Event('loadedmetadata')))
  return video
}
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('URL', class extends URL {
    static createObjectURL = vi.fn(() => 'blob:video')
    static revokeObjectURL = vi.fn()
  })
  Object.defineProperty(HTMLDialogElement.prototype, 'showModal', { configurable: true, value: vi.fn(function(this: HTMLDialogElement) { this.open = true }) })
  Object.defineProperty(HTMLDialogElement.prototype, 'close', { configurable: true, value: vi.fn(function(this: HTMLDialogElement) { this.open = false }) })
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue(null)
  vi.spyOn(HTMLMediaElement.prototype, 'pause').mockImplementation(() => {})
  vi.mocked(renderEditedStoryVideo).mockReset().mockResolvedValue(exported)
  publish.mockClear(); save.mockClear()
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})
afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  vi.restoreAllMocks()
  vi.unstubAllGlobals()
})
describe('video story composer', () => {
  it('uses the common layer tools and retains original sound by default', async () => {
    const video = await render()
    expect(video.muted).toBe(false)
    expect(host.querySelector('canvas')).not.toBeNull()
    for (const name of ['Aa', 'Image', 'Sticker', 'Filter', 'Draw', 'Jamendo']) expect(host.querySelector('button[aria-label="' + name + '"]')).not.toBeNull()
    await click('button:has(.lucide-send)')
    expect(renderEditedStoryVideo).not.toHaveBeenCalled()
    expect(publish).toHaveBeenCalledWith(file, undefined, expect.objectContaining({ videoMuted: false }))
  })
  it('toggles original sound and exports a silent file instead of uploading the original', async () => {
    const video = await render()
    await click('button:has(.lucide-volume-2)')
    expect(video.muted).toBe(true)
    await click('button:has(.lucide-volume-x)')
    expect(video.muted).toBe(false)
    await click('button:has(.lucide-volume-2)')
    await click('button:has(.lucide-send)')
    expect(renderEditedStoryVideo).toHaveBeenCalledWith(file, expect.objectContaining({ muted: true }), expect.any(AbortSignal))
    expect(publish).toHaveBeenCalledWith(exported, undefined, expect.objectContaining({ videoMuted: true }))
  })
  it('restores mute from a draft and exports edited layers', async () => {
    const scene = { ...emptyComposition, layers: [{ id: 'text', kind: 'text' as const, text: 'Hello', color: '#fff', x: 360, y: 640, scale: 1, rotation: 0 }] }
    const video = await render({ scene, music: null, videoMuted: true })
    expect(video.muted).toBe(true)
    await click('button:has(.lucide-send)')
    expect(renderEditedStoryVideo).toHaveBeenCalledWith(file, expect.objectContaining({ scene, muted: true }), expect.any(AbortSignal))
  })
  it('does not upload the original when muted export fails', async () => {
    await render({ scene: emptyComposition, music: null, videoMuted: true })
    vi.mocked(renderEditedStoryVideo).mockRejectedValueOnce(new Error('encoder failed'))
    await click('button:has(.lucide-send)')
    expect(publish).not.toHaveBeenCalled()
    expect(host.querySelector('[role="alert"]')).not.toBeNull()
    expect(host.querySelector('video')?.muted).toBe(true)
  })
})
