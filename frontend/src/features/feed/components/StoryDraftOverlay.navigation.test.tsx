// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import StoryDraftOverlay from './StoryDraftOverlay'
import type { StoryDraft } from '../types'

const db = vi.hoisted(() => ({ saveStoryDraft: vi.fn(), deleteStoryDraft: vi.fn(), listStoryDraftKeys: vi.fn(async () => []), loadStoryDraft: vi.fn() }))
vi.mock('../lib/storyDraftStorage', () => db)
vi.mock('../../profile', () => ({ ProfileOverlay: ({ children }: { children: React.ReactNode }) => children }))
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  vi.stubGlobal('ResizeObserver', class { observe() {} disconnect() {} })
  Object.defineProperty(HTMLDialogElement.prototype, 'showModal', { configurable: true, value: vi.fn() })
  Object.defineProperty(HTMLDialogElement.prototype, 'close', { configurable: true, value: vi.fn() })
})
afterEach(() => { vi.restoreAllMocks(); vi.unstubAllGlobals(); vi.clearAllMocks() })

async function mount(initial: StoryDraft) {
  const host = document.createElement('div')
  const root = createRoot(host)
  function Probe() {
    const [draft, setDraft] = useState<StoryDraft | null>(initial)
    return draft && <StoryDraftOverlay storyDraft={draft} setStoryDraft={setDraft} draftKey="7"
      storyBusy={false} mediaUploading={null} createStory={vi.fn()} />
  }
  await act(async () => root.render(<Probe />))
  return { host, close: () => act(async () => root.unmount()) }
}

it('opens the replacement picker and keeps the original video if the picker is cancelled', async () => {
  vi.stubGlobal('URL', class extends URL { static createObjectURL() { return 'blob:clip' } static revokeObjectURL() {} })
  const { host, close } = await mount({ kind: 'media', file: new File(['v'], 'clip.mp4') })
  try {
    const picker = vi.spyOn(host.querySelector<HTMLInputElement>('input[type=file]')!, 'click')
    await act(async () => host.querySelector<HTMLButtonElement>('button[aria-label="Chọn lại ảnh hoặc video"]')!.click())
    expect(picker).toHaveBeenCalledOnce()
    expect(host.querySelector('[role=alertdialog]')).toBeNull()
    expect(host.querySelector('video')?.getAttribute('src')).toBe('blob:clip')
  } finally { await close() }
})

it('returns to the type chooser while preserving text edits', async () => {
  const input = { text: 'Keep this', background: 'berry' as const }
  const { host, close } = await mount({ kind: 'text', input })
  try {
    await act(async () => host.querySelector<HTMLButtonElement>('form button[type=button]')!.click())
    expect(db.saveStoryDraft).toHaveBeenCalledWith('7', { kind: 'text', input })
    expect(host.querySelector('[role=group]')).not.toBeNull()
    expect(host.querySelector('[role=alertdialog]')).toBeNull()
  } finally { await close() }
})